// A try-on picture: the person's photo with the chosen clothes fitted over it, in layers.
import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/rendering.dart';

import '../engine/colors.dart' show ColourInfo;
import '../models.dart';
import 'accessories.dart';
import 'compose.dart';
import 'fit.dart';
import 'pose.dart' show BodyPose, tryOnPoseProblem;
import 'straight.dart';

/// One thing to put on: a cutout and what it is.
class TryPiece {
  final String name;
  final String image; // blob key of the transparent PNG
  final Category category;
  final List<double>? joints; // the wearer's joints in cutout pixels, when cut from a worn photo
  final int? w, h; // the cutout's size when the joints were noted
  final List<ColourInfo> colours;
  final FitAdjust adjust; // the person's own nudges to the automatic fit
  final String? style;
  TryPiece({
    required this.name,
    required this.image,
    required this.category,
    this.style,
    this.joints,
    this.w,
    this.h,
    this.colours = const [],
    this.adjust = FitAdjust.none,
  });

  factory TryPiece.item(Item it, {FitAdjust adjust = FitAdjust.none}) => TryPiece(
    name: it.name,
    image: it.image!,
    category: it.category,
    style: it.style,
    joints: it.joints,
    w: it.imageW,
    h: it.imageH,
    colours: it.colours,
    adjust: adjust,
  );
  factory TryPiece.look(LookPiece p, {FitAdjust adjust = FitAdjust.none}) => TryPiece(
    name: p.name,
    image: p.image,
    category: p.category,
    style: p.style,
    joints: p.joints,
    w: p.w,
    h: p.h,
    colours: p.colours,
    adjust: adjust,
  );

  /// How it is put on ([tryOnLayer]); -1 when it is not placed.
  int get kind => tryOnLayer(category, style);
}

/// Nudges to a garment's automatic fit: up or down (in steps of 2% of the torso), bigger or
/// smaller, longer or shorter (in steps of 4%). Kept per garment, so it stays as set.
class FitAdjust {
  final int up, size, length;
  const FitAdjust({this.up = 0, this.size = 0, this.length = 0});
  static const none = FitAdjust();
  static const limit = 6; // steps either way

  bool get isNone => up == 0 && size == 0 && length == 0;
  FitAdjust copyWith({int? up, int? size, int? length}) => FitAdjust(
    up: (up ?? this.up).clamp(-limit, limit),
    size: (size ?? this.size).clamp(-limit, limit),
    length: (length ?? this.length).clamp(-limit, limit),
  );
  List<int> toJson() => [up, size, length];
  static FitAdjust fromJson(Object? j) {
    if (j is! List || j.length != 3 || j.any((v) => v is! num)) return none;
    return const FitAdjust().copyWith(up: (j[0] as num).toInt(), size: (j[1] as num).toInt(), length: (j[2] as num).toInt());
  }
  @override
  String toString() => '$up/$size/$length';

  /// The adjustments kept in the app's settings, by garment picture.
  static FitAdjust of(Map<String, dynamic> settings, String image) => fromJson((settings['tryOnAdjust'] as Map?)?[image]);

  /// How far down each arm the sleeves reach once adjusted: grown with the size and length, and
  /// moved with the garment (raising it raises the sleeve hem along the upper arm).
  List<double> sleeveReach(List<double> reach, List<V2> body) {
    if (isNone) return reach;
    final f = BodyFrame(body);
    final grow = (1 + 0.04 * size) * (1 + 0.04 * length);
    final shift = f.dn * (-0.02 * up * f.torso);
    return [
      for (final (k, sh, el) in const [(0, jLS, jLE), (1, jRS, jRE)])
        if (k < reach.length) reach[k] <= 0 ? reach[k] : math.max(0.0, reach[k] * grow + shift.dot((body[el] - body[sh]).unit)),
    ];
  }

  /// Move the fitted garment's corners: scaled about its anchor (the shoulders for a top, the
  /// waist for bottoms), stretched below it, shifted up or down.
  void apply(FitMesh mesh, List<V2> body, {required bool lower}) {
    if (isNone) return;
    final f = BodyFrame(body);
    final anchor = lower ? (body[jLH] + body[jRH]) / 2 - f.dn * (0.12 * f.torso) : f.ms;
    final k = 1 + 0.04 * size, kl = 1 + 0.04 * length;
    final shift = f.dn * (-0.02 * up * f.torso);
    final ax = f.across, dn = f.dn;
    final d = mesh.dst;
    for (var i = 0; i + 1 < d.length; i += 2) {
      final p = V2(d[i], d[i + 1]) - anchor;
      final a = p.dot(ax) * k;
      var b = p.dot(dn) * k;
      if (b > 0) b *= kl;
      final q = anchor + ax * a + dn * b + shift;
      d[i] = q.x;
      d[i + 1] = q.y;
    }
  }
}

/// How a piece is put on (see the kinds in compose.dart), in drawing order: shoes, bottoms, tops
/// and dresses, a belt, outer layers, a scarf, a bag, a hat, jewellery, a bracelet, watch, anklet or ring. -1
/// for an accessory whose kind is not known.
int tryOnLayer(Category c, [String? style]) => switch (c) {
  Category.shoes => kindShoes,
  Category.bottom => kindBottom,
  Category.top || Category.dress => kindTop,
  Category.outer => kindOuter,
  Category.accessory => switch (style) {
    'bag' => kindBag,
    'belt' => kindBelt,
    'hat' => kindHat,
    'scarf' => kindScarf,
    'jewellery' || 'necklace' || 'earrings' => kindJewel,
    'bracelet' || 'watch' || 'anklet' || 'ring' => kindWrist,
    _ => -1,
  },
};

class TryOnScene {
  final ui.Image picture;
  final List<TryPiece> shown;
  final List<TryPiece> left; // pieces that could not be shown (shoes, accessories, no cutout)
  final Map<String, String> notStraight; // of those, the ones whose photo is not straight (by image key): why

  /// A new top leaves a wide part of the body bare where the person's own top shows in the photo
  /// (a strapless or cropped top over a T-shirt): their own top still shows there.
  final bool ownTopShows;
  TryOnScene(this.picture, this.shown, this.left, [this.notStraight = const {}, this.ownTopShows = false]);

  Size get size => Size(picture.width.toDouble(), picture.height.toDouble());

  void paint(Canvas canvas) => canvas.drawImage(picture, Offset.zero, Paint()..filterQuality = FilterQuality.medium);

  /// The picture as a PNG (at the photo's own size).
  Future<Uint8List> png() async {
    final data = await picture.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  void dispose() => picture.dispose();
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

Future<Uint8List> _pixels(ui.Image img) async => (await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();

Future<ui.Image> _image(Uint8List rgba, int w, int h) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

Future<R> _bg<R>(R Function() f) => kIsWeb ? Future<R>(f) : Isolate.run(f);

/// The run of marked cells on row [y] of a [cw]-wide grid that holds column [cx] (or is nearest to it).
(int, int)? _runAt(Uint8List grid, int cw, int y, int cx) {
  final row = y * cw;
  if (cx < 0 || cx >= cw) return null;
  var best = -1;
  for (var d = 0; d < cw; d++) {
    if (cx - d >= 0 && grid[row + cx - d] != 0) {
      best = cx - d;
      break;
    }
    if (cx + d < cw && grid[row + cx + d] != 0) {
      best = cx + d;
      break;
    }
    if (d > cw ~/ 8) break;
  }
  if (best < 0) return null;
  var a = best, b = best;
  while (a > 0 && grid[row + a - 1] != 0) {
    a--;
  }
  while (b < cw - 1 && grid[row + b + 1] != 0) {
    b++;
  }
  return (a, b);
}

/// How much bigger a fitted garment should be to cover the clothes the person has on: (widen,
/// lengthen). Never more than a little: the garment keeps its own look.
/// [target]: what to cover, one byte per photo pixel (non-zero = cover).
(double, double) coverFactors(FitMesh mesh, GarmentMask m, List<V2> body, Uint8List target, int w, int h, {required bool lower, double maxWiden = 1.2}) {
  const cell = 4;
  final cw = (w / cell).ceil(), ch = (h / cell).ceil();
  final mine = Uint8List(cw * ch), theirs = Uint8List(cw * ch);
  final st = math.max(1, (math.max(m.w, m.h) / 160).round());
  for (var y = 0; y < m.h; y += st) {
    for (var x = 0; x < m.w; x += st) {
      if (m.a[y * m.w + x] == 0) continue;
      final p = mesh.map(x.toDouble(), y.toDouble());
      final gx = (p.x / cell).floor(), gy = (p.y / cell).floor();
      if (gx < 0 || gy < 0 || gx >= cw || gy >= ch) continue;
      // points are sparse: mark a small block so the garment reads as solid
      for (var dy = 0; dy <= (st * mesh.skeleton.s / cell).ceil(); dy++) {
        for (var dx = 0; dx <= (st * mesh.skeleton.s / cell).ceil(); dx++) {
          if (gx + dx < cw && gy + dy < ch) mine[(gy + dy) * cw + gx + dx] = 1;
        }
      }
    }
  }
  for (var gy = 0; gy < ch; gy++) {
    for (var gx = 0; gx < cw; gx++) {
      final x = math.min(w - 1, gx * cell + cell ~/ 2), y = math.min(h - 1, gy * cell + cell ~/ 2);
      if (target[y * w + x] != 0) theirs[gy * cw + gx] = 1;
    }
  }
  final shY = (body[jLS].y + body[jRS].y) / 2, hipY = (body[jLH].y + body[jRH].y) / 2;
  final kneeY = (body[jLK].y + body[jRK].y) / 2;
  final cx = ((body[jLH].x + body[jRH].x) / 2 / cell).round();
  double ratio(double fromY, double toY) {
    final r = <double>[];
    for (var gy = (fromY / cell).floor(); gy <= (toY / cell).ceil() && gy < ch; gy++) {
      if (gy < 0) continue;
      final a = _runAt(mine, cw, gy, cx), b = _runAt(theirs, cw, gy, cx);
      if (a == null || b == null) continue;
      // only clothes that overlap the garment's row count (not a bag or a sleeve off to the side)
      if (b.$2 < a.$1 || b.$1 > a.$2) continue;
      r.add((b.$2 - b.$1 + 1) / (a.$2 - a.$1 + 1));
    }
    if (r.length < 3) return 1;
    r.sort();
    return r[r.length ~/ 2];
  }

  if (lower) {
    final widen = ratio(hipY + 0.2 * (kneeY - hipY), hipY + 0.6 * (kneeY - hipY)).clamp(1.0, 1.15);
    return (widen, 1.0);
  }
  final widen = math.max(
    ratio(shY + 0.55 * (hipY - shY), shY + 0.9 * (hipY - shY)),
    // an outer layer also has to cover the shoulders of what is under it
    maxWiden > 1.2 ? ratio(shY + 0.05 * (hipY - shY), shY + 0.3 * (hipY - shY)) : 1.0,
  ).clamp(1.0, maxWiden);
  // the lowest row each reaches in the middle of the body
  final band = math.max(1, (0.25 * (body[jLH] - body[jRH]).len / cell).round());
  int hem(Uint8List g) {
    for (var gy = ch - 1; gy >= 0; gy--) {
      var n = 0;
      for (var gx = cx - band; gx <= cx + band; gx++) {
        if (gx >= 0 && gx < cw && g[gy * cw + gx] != 0) n++;
      }
      if (n > band) return gy * cell;
    }
    return -1;
  }

  final newHem = hem(mine), oldHem = hem(theirs);
  var lengthen = 1.0;
  if (newHem > shY + 0.3 * (hipY - shY) && oldHem > newHem) {
    lengthen = ((oldHem + cell - shY) / (newHem - shY)).clamp(1.0, 1.15);
  }
  return (widen, lengthen);
}

/// A garment made ready to be fitted (again and again, for a live preview): its picture with any
/// arms that came with it taken out, its shape, and its wearer's joints.
class PreparedPiece {
  final TryPiece piece;
  final ui.Image image;
  final GarmentMask mask;
  final List<V2>? wearer;
  final int kind;

  /// Why it cannot be tried on: its photo is not straight (see straight.dart); null when it can.
  final String? notStraight;
  PreparedPiece(this.piece, this.image, this.mask, this.wearer, this.kind, [this.notStraight]);
  bool get lower => piece.category == Category.bottom;
  FitMesh fit(List<V2> body, {double widen = 1, double lengthen = 1}) =>
      fitGarment(mask, body, lower: lower, wearer: wearer, widen: widen, lengthen: lengthen, strapless: piece.category == Category.top && isStrapless(piece.style));
  bool _disposed = false;
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    image.dispose();
  }
}

/// Garments prepared for one screen, by image key and kind, shared by every picture it builds (two
/// pictures being built at once share one preparation). After [dispose], nothing is kept: a
/// picture still being built prepares its own and lets them go.
class PieceCache {
  final _pieces = <String, Future<PreparedPiece?>>{};
  bool _closed = false;
  bool get closed => _closed;

  Future<PreparedPiece?> get(TryPiece p, Future<Uint8List?> Function(String key) blob) =>
      _closed ? preparePiece(p, blob) : _pieces.putIfAbsent('${p.image}|${p.kind}', () => preparePiece(p, blob));

  void dispose() {
    _closed = true;
    for (final f in _pieces.values) {
      f.then((p) => p?.dispose(), onError: (Object _) {});
    }
    _pieces.clear();
  }
}

/// Read and prepare one garment; null when it cannot be placed on a body (shoes, accessories,
/// a missing or empty picture).
Future<PreparedPiece?> preparePiece(TryPiece p, Future<Uint8List?> Function(String key) blob) async {
  final kind = p.kind;
  final bytes = kind < 0 ? null : await blob(p.image);
  if (bytes == null) return null;
  var img = await _decode(bytes);
  final gw = img.width, gh = img.height;
  var rgba = await _pixels(img);
  List<V2>? wearer;
  if (isClothesKind(kind) && p.joints != null && p.joints!.length == jointCount * 2) {
    final sx = gw / (p.w ?? gw), sy = gh / (p.h ?? gh);
    wearer = [for (final j in jointsFromList(p.joints!)) V2(j.x * sx, j.y * sy)];
    // arms and hands that came with a garment cut from a worn photo
    final px = rgba, wr = wearer;
    final (cleaned, n) = await _bg(() {
      final copy = Uint8List.fromList(px);
      final n = clearWornArms(copy, gw, gh, wr);
      return (copy, n);
    });
    if (n > 0) {
      rgba = cleaned;
      img.dispose();
      img = await _image(rgba, gw, gh);
    }
  }
  final mask = GarmentMask.fromRgba(gw, gh, rgba);
  if (mask.rowRange == null) {
    img.dispose();
    return null;
  }
  return PreparedPiece(p, img, mask, wearer, kind, straightIssue(mask, kind, wearer, full: p.category == Category.dress, style: p.style));
}

/// The fitted garment as triangles to draw (dispose after drawing).
ui.Vertices meshVertices(FitMesh m) => ui.Vertices.raw(ui.VertexMode.triangles, m.dst, textureCoordinates: m.src, indices: m.indices);

/// Paint that fills triangles with a garment's picture.
Paint garmentPaint(ui.Image img, {double opacity = 1}) => Paint()
  ..filterQuality = FilterQuality.medium
  ..color = Color.fromRGBO(0, 0, 0, opacity)
  ..shader = ui.ImageShader(img, TileMode.clamp, TileMode.clamp, Matrix4.identity().storage, filterQuality: FilterQuality.medium);

/// Build the picture. [blob] reads a stored image by key.
///
/// [plain]: the person on a plain studio background (once the photo's clothes pass is done).
/// [cache]: garments prepared by an earlier picture (kept there for the next one; whoever owns
/// the cache disposes them).
Future<TryOnScene> buildTryOn(
  TryOnBody body,
  List<TryPiece> pieces,
  Future<Uint8List?> Function(String key) blob, {
  bool plain = false,
  PieceCache? cache,
}) async {
  final photoBytes = await blob(body.photo);
  if (photoBytes == null) throw StateError('The try-on photo is missing');
  final photo = await _decode(photoBytes);
  final w = photo.width, h = photo.height;
  final photoPx = await _pixels(photo);
  photo.dispose();
  // joints were noted at the stored size; follow the picture if it decodes at another
  final kx = w / body.w, ky = h / body.h;
  final joints = [for (final j in jointsFromList(body.joints)) V2(j.x * kx, j.y * ky)];
  final head = body.head == null ? null : [for (final j in jointsFromList(body.head!)) V2(j.x * kx, j.y * ky)];
  final hands = body.hands == null ? null : [for (final j in jointsFromList(body.hands!)) V2(j.x * kx, j.y * ky)];
  Uint8List? clothes;
  if (body.clothes != null) {
    final c = await blob(body.clothes!);
    if (c != null) {
      final img = await _decode(c);
      if (img.width == w && img.height == h) clothes = await _pixels(img);
      img.dispose();
    }
  }
  final ordered = [...pieces]..sort((a, b) => a.kind.compareTo(b.kind));
  // a photo in the try-on pose (every photo taken now is)
  final inPose = tryOnPoseProblem(BodyPose(joints, List.filled(jointCount, 1.0), 1, w, h)) == null;
  final layers = <ComposeLayer>[];
  // what each new garment should cover: the person's own top / bottoms; an outer layer also
  // covers the new tops under it
  Uint8List? oldTop, oldBottom;
  if (clothes != null) {
    oldTop = Uint8List(w * h);
    oldBottom = Uint8List(w * h);
    for (var i = 0; i < w * h; i++) {
      oldTop[i] = clothes[i * 4] > 127 ? 1 : 0;
      oldBottom[i] = clothes[i * 4 + 1] > 127 ? 1 : 0;
    }
  }
  Uint8List? innerTops;
  final shown = <TryPiece>[], left = <TryPiece>[];
  final notStraight = <String, String>{};
  for (final p in ordered) {
    PreparedPiece? prepared;
    ui.Vertices? vertices;
    ui.Image? layerImg;
    try {
      prepared = cache == null ? await preparePiece(p, blob) : await cache.get(p, blob);
      if (prepared == null) {
        left.add(p);
        continue;
      }
      // only garments photographed straight are fitted to the pose
      final issue = prepared.notStraight;
      if (issue != null) {
        left.add(p);
        notStraight[p.image] = issue;
        continue;
      }
      final kind = prepared.kind, mask = prepared.mask;
      if (!isClothesKind(kind)) {
        // shoes at the feet, a bag at a hand: placed whole
        final places = switch (kind) {
          kindShoes => shoePlacements(mask, joints, floor: clothes == null ? null : floorOf(w, h, clothes, joints)),
          kindBelt => [?beltPlacement(mask, joints)],
          kindHat => [if (head != null) ?hatPlacement(mask, joints, head)],
          kindScarf => [?scarfPlacement(mask, joints)],
          kindJewel => jewelPlacements(mask, joints, head, form: p.style),
          kindWrist when p.style == 'ring' => ringPlacements(mask, joints, hands),
          kindWrist => wristPlacements(
            mask,
            joints,
            form: p.style,
            shows: p.style == 'anklet'
                ? (left: ankleShows(photoPx, w, h, joints, jLK, jLA, head), right: ankleShows(photoPx, w, h, joints, jRK, jRA, head))
                // in the try-on pose the hands are out at the sides, in view; an older photo is checked
                : inPose
                ? (left: true, right: true)
                : (left: handShows(photoPx, w, h, joints, jLE, jLW, head), right: handShows(photoPx, w, h, joints, jRE, jRW, head)),
            fit: limbFit(photoPx, w, h, head),
            covered: (c, joint) {
              if (joint == jLW || joint == jRW) {
                // a wrist: covered when a new sleeve reaches it (a top drawn under the arm beside
                // the body does not count: the arm comes in front of it)
                final side = joint == jLW ? 0 : 1;
                final (s0, e0) = side == 0 ? (jLS, jLE) : (jRS, jRE);
                final upper = (joints[e0] - joints[s0]).len, fore = (joints[joint] - joints[e0]).len;
                return layers.any((l) => isTopKind(l.kind) && l.sleeve[side] >= upper + 0.9 * fore);
              }
              final x = c.dx.round(), y = c.dy.round();
              if (x < 0 || y < 0 || x >= w || y >= h) return false;
              final i = (y * w + x) * 4 + 3;
              return layers.any((l) => isClothesKind(l.kind) && l.rgba[i] > 127);
            },
          ),
          _ => [?bagPlacement(mask, joints)],
        };
        if (places.isEmpty) {
          left.add(p);
          continue;
        }
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        final paint = Paint()..filterQuality = FilterQuality.medium;
        for (final pl in places) {
          canvas.save();
          if (pl.angle != 0) {
            canvas.translate(pl.dst.center.dx, pl.dst.center.dy);
            canvas.rotate(pl.angle);
            canvas.translate(-pl.dst.center.dx, -pl.dst.center.dy);
          }
          if (pl.mirror) {
            canvas.translate(pl.dst.center.dx, 0);
            canvas.scale(-1, 1);
            canvas.translate(-pl.dst.center.dx, 0);
          }
          canvas.drawImageRect(prepared.image, pl.src, pl.dst, paint);
          canvas.restore();
        }
        layerImg = await rec.endRecording().toImage(w, h);
        layers.add(ComposeLayer(await _pixels(layerImg), kind));
        shown.add(p);
        continue;
      }
      final lower = prepared.lower;
      var mesh = prepared.fit(joints);
      Uint8List? target = lower ? oldBottom : oldTop;
      if (kind == kindOuter && innerTops != null) {
        target = Uint8List.fromList(innerTops);
        if (oldTop != null) {
          for (var i = 0; i < w * h; i++) {
            target[i] |= oldTop[i];
          }
        }
      }
      if (target != null) {
        final (widen, lengthen) = coverFactors(mesh, mask, joints, target, w, h, lower: lower, maxWiden: kind == kindOuter ? 1.3 : 1.2);
        if (widen > 1.01 || lengthen > 1.01) mesh = prepared.fit(joints, widen: widen, lengthen: lengthen);
      }
      p.adjust.apply(mesh, joints, lower: lower);
      // draw the fitted garment on its own
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      vertices = meshVertices(mesh);
      canvas.drawVertices(vertices, BlendMode.srcOver, garmentPaint(prepared.image));
      layerImg = await rec.endRecording().toImage(w, h);
      final layerPx = await _pixels(layerImg);
      layers.add(ComposeLayer(layerPx, kind, sleeve: p.adjust.sleeveReach(mesh.sleeve, joints)));
      if (kind == kindTop) {
        final t = innerTops ??= Uint8List(w * h);
        for (var i = 0; i < w * h; i++) {
          if (layerPx[i * 4 + 3] > 127) t[i] = 1;
        }
      }
      shown.add(p);
    } catch (e) {
      // one garment that cannot be placed does not spoil the picture
      debugPrint('Could not place ${p.name}: $e');
      left.add(p);
    } finally {
      layerImg?.dispose();
      vertices?.dispose();
      // (a cache closed meanwhile has let its own go; disposing twice is harmless)
      if (cache == null || cache.closed) prepared?.dispose();
    }
  }
  final job = ComposeJob(w, h, photoPx, clothes, jointsToList(joints), layers, plain: plain);
  final (out, ownTopShows) = await _bg(() => composeTryOnNoting(job));
  return TryOnScene(await _image(out, w, h), shown, left, notStraight, ownTopShows);
}

/// Draws a scene to fit its box.
class TryOnPainter extends CustomPainter {
  final TryOnScene scene;
  TryOnPainter(this.scene);
  @override
  void paint(Canvas canvas, Size size) {
    final s = scene.size;
    final k = (size.width / s.width) < (size.height / s.height) ? size.width / s.width : size.height / s.height;
    canvas.save();
    canvas.translate((size.width - s.width * k) / 2, (size.height - s.height * k) / 2);
    canvas.scale(k);
    canvas.clipRect(Offset.zero & s);
    scene.paint(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(TryOnPainter old) => old.scene != scene;
}

/// The straight-photo verdicts for a stored cutout (see `straightIssues`), worked out again: after
/// the cutout is edited, or for a piece kept before the check changed. [joints]: whoever wore it,
/// in [w] x [h] cutout pixels (the size it was cut out at; the stored picture may be smaller).
Future<Map<String, String>> straightIssuesOfCutout(Uint8List png, {List<double>? joints, int? w, int? h}) async {
  final img = await _decode(png);
  final gw = img.width, gh = img.height;
  final rgba = await _pixels(img);
  img.dispose();
  List<V2>? wearer;
  if (joints != null && joints.length == jointCount * 2) {
    final sx = gw / (w ?? gw), sy = gh / (h ?? gh);
    wearer = [for (final j in jointsFromList(joints)) V2(j.x * sx, j.y * sy)];
  }
  final worn = wearer;
  return _bg(() => straightIssues(GarmentMask.fromRgba(gw, gh, rgba), worn));
}
