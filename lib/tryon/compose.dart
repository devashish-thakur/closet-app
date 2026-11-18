// The finishing pass of a try-on picture, on raw pixels (pure Dart, run in a background isolate).
//
// The fitted clothes are already drawn, one picture per layer. This pass puts them together over
// the photo so they look worn rather than pasted:
//  - the photo's own light and shadow on the body (taken from the clothes the person has on) is
//    carried over to the new clothes;
//  - where the clothes in the photo still show at the edge of a new garment, that garment's
//    fabric is continued over them (mirrored from just inside its edge);
//  - hands, and arms below a sleeve, stay in front of the clothes;
//  - a soft shadow falls where a garment ends.
// Also here: taking arms and hands out of a garment cut from a photo of someone wearing it.
import 'dart:math' as math;
import 'dart:typed_data';

import '../engine/imageops.dart' show closeMask, components, dilate, erode, gaussBlur, isSkin, rgbToLab;
import 'accessories.dart' show floorOf;
import 'fit.dart';

/// Layer kinds, in the order they are drawn: shoes (under trouser hems), bottoms, tops and
/// dresses, a belt, outer layers, a scarf, a bag (in front), a hat, jewellery, what is worn round
/// a wrist or an ankle (a bracelet or bangle, a watch, an anklet).
const kindShoes = 0, kindBottom = 1, kindTop = 2, kindBelt = 3, kindOuter = 4, kindScarf = 5, kindBag = 6, kindHat = 7, kindJewel = 8, kindWrist = 9;

/// A top, dress or outer layer: what has sleeves and a hem.
bool isTopKind(int kind) => kind == kindTop || kind == kindOuter;

/// A garment worn on the body (not shoes or a bag): its fabric may be continued over old clothes.
bool isClothesKind(int kind) => kind == kindBottom || isTopKind(kind);

class ComposeLayer {
  final Uint8List rgba; // photo-sized, straight alpha
  final int kind;
  final List<double> sleeve; // for tops: how far along each arm the sleeve reaches (photo px)
  ComposeLayer(this.rgba, this.kind, {this.sleeve = const [0, 0]});
}

class ComposeJob {
  final int w, h;
  final Uint8List photo; // RGBA
  /// What the person wears in the photo: R = top or dress, G = bottoms or dress, B = the person
  /// (0..255, photo-sized RGBA); null when it is not known.
  final Uint8List? clothes;
  final List<double> joints; // x, y pairs (see fit.dart)
  final List<ComposeLayer> layers; // in drawing order

  /// Put the person on a plain studio background (needs [clothes], which says where they are).
  final bool plain;
  ComposeJob(this.w, this.h, this.photo, this.clothes, this.joints, this.layers, {this.plain = false});

  /// Set by [composeTryOn]: a new top leaves a wide part of the body bare where the person's own
  /// top shows in the photo, so it shows there (see [ownTopShowing]).
  bool ownTopShows = false;
}

/// The studio background: warm light grey, a little darker toward the floor.
List<int> _studio(int y, int h) {
  final t = y / math.max(1, h - 1);
  return [(244 - 22 * t).round(), (242 - 22 * t).round(), (238 - 22 * t).round()];
}

/// Replace everything but the person (and the clothes on them) with the studio background.
/// Only the person whose joints these are is kept, not others in the photo.
/// [notPerson]: pixels that are no longer the person (old feet filled with floor).
void plainBackground(Uint8List out, int w, int h, Uint8List clothes, List<V2> joints, Float32List covered, [Uint8List? notPerson]) {
  final n = w * h;
  final j = joints;
  final f = BodyFrame(j);
  final up = f.dn * -1;
  // where this person's body can be: limbs as capsules, the torso, the head (the person matte
  // alone also takes in things beside them: a plant, a cushion, someone else)
  final sw = f.shW;
  V2 ext(V2 a, V2 b, double k) => b + (b - a) * k;
  final segs = <(V2, V2, double)>[
    for (final (s0, e, wr) in const [(jLS, jLE, jLW), (jRS, jRE, jRW)]) ...[
      (j[s0], j[e], 0.24 * sw),
      (j[e], j[wr], 0.21 * sw),
      (j[wr], ext(j[e], j[wr], 0.5), 0.24 * sw),
    ],
    for (final (hp, k, an) in const [(jLH, jLK, jLA), (jRH, jRK, jRA)]) ...[
      (j[hp], j[k], 0.33 * sw),
      (j[k], j[an], 0.28 * sw),
      (j[an], j[an] + f.dn * (0.25 * f.torso), 0.3 * sw),
    ],
    (f.ms, f.mh, 0.68 * sw), // the torso
    (f.ms, f.ms + up * (0.35 * f.torso), 0.24 * sw), // the neck
  ];
  final head = f.ms + up * (0.62 * f.torso);
  final hr = 0.5 * sw, hry = 0.48 * f.torso;
  bool body(double x, double y) {
    final hx = (x - head.x) / hr, hy = (y - head.y) / hry;
    if (hx * hx + hy * hy <= 1) return true;
    for (final (a, b, r) in segs) {
      if (_seg(x, y, a, b).$1 <= r) return true;
    }
    return false;
  }

  final person = Uint8List(n);
  final minX = j.map((p) => p.x).reduce(math.min) - sw, maxX = j.map((p) => p.x).reduce(math.max) + sw;
  final minY = head.y - hry - 2, maxY = math.max(j[jLA].y, j[jRA].y) + 0.3 * f.torso;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (covered[i] > 0.5) {
        person[i] = 1; // the new clothes
      } else if (notPerson != null && notPerson[i] != 0) {
        continue;
      } else if ((clothes[i * 4 + 2] > 127 || clothes[i * 4] > 127 || clothes[i * 4 + 1] > 127) &&
          x >= minX &&
          x <= maxX &&
          y >= minY &&
          y <= maxY &&
          body(x + .5, y + .5)) {
        person[i] = 1; // the person, and what they wear, within their body's outline
      }
    }
  }
  // the piece of "person" that holds this body (shoulders to hips), not someone beside them
  final comp = components(person, w, h);
  final keep = <int>{};
  for (final p in [(j[jLS] + j[jRS]) / 2, (j[jLH] + j[jRH]) / 2, j[jLS], j[jRS]]) {
    final x = p.x.round().clamp(0, w - 1), y = p.y.round().clamp(0, h - 1);
    final l = comp.labels[y * w + x];
    if (l != 0) keep.add(l);
  }
  final m = Float32List(n);
  for (var i = 0; i < n; i++) {
    final l = comp.labels[i];
    if (l != 0 && (keep.isEmpty || keep.contains(l))) m[i] = 1;
  }
  final soft = gaussBlur(m, w, h, math.max(0.8, 0.0015 * h));
  // a soft shadow on the floor under the feet
  final feet = (joints[jLA] + joints[jRA]) / 2, footW = math.max(8.0, (joints[jLA] - joints[jRA]).len * 1.4 + 0.3 * (joints[jLS] - joints[jRS]).len);
  for (var y = 0; y < h; y++) {
    final bg = _studio(y, h);
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      final a = math.max(soft[i], covered[i]).clamp(0.0, 1.0);
      if (a >= 0.999) continue;
      var shade = 1.0;
      final dx = (x - feet.x) / footW, dy = (y - feet.y) / (0.18 * footW);
      final r2 = dx * dx + dy * dy;
      if (r2 < 1) shade = 1 - 0.22 * (1 - r2);
      for (var c = 0; c < 3; c++) {
        out[i * 4 + c] = (out[i * 4 + c] * a + bg[c] * shade * (1 - a)).round().clamp(0, 255);
      }
    }
  }
}

double _luma(Uint8List p, int i) => 0.299 * p[i * 4] + 0.587 * p[i * 4 + 1] + 0.114 * p[i * 4 + 2];

/// Light and shade on the body, 1 = average: the low-frequency brightness of the clothes the
/// person has on (their pattern blurred away), relative to that garment's average. Top and
/// bottoms are measured apart, so a white shirt over dark jeans is not mistaken for light.
Float32List bodyShading(int w, int h, Uint8List photo, Uint8List clothes) {
  final n = w * h;
  final out = Float32List(n)..fillRange(0, n, 1);
  final sigma = 0.03 * math.max(w, h);
  final maps = <(Float32List, Float32List, double)>[];
  for (final ch in const [0, 1]) {
    final y = Float32List(n), m = Float32List(n);
    var sum = 0.0;
    var count = 0;
    for (var i = 0; i < n; i++) {
      // the bottoms' share of a dress is measured with the top
      if (clothes[i * 4 + ch] > 127 && (ch == 0 || clothes[i * 4] <= 127)) {
        m[i] = 1;
        final v = _luma(photo, i);
        y[i] = v;
        sum += v;
        count++;
      }
    }
    if (count < 200) continue;
    maps.add((gaussBlur(y, w, h, sigma), gaussBlur(m, w, h, sigma), math.max(12.0, sum / count)));
  }
  for (var i = 0; i < n; i++) {
    // the garment that is most present around this pixel
    var best = -1;
    var bestDen = 0.02;
    for (var k = 0; k < maps.length; k++) {
      if (maps[k].$2[i] > bestDen) {
        bestDen = maps[k].$2[i];
        best = k;
      }
    }
    if (best < 0) continue;
    final (num, den, ref) = maps[best];
    final s = ((num[i] / den[i]) / ref).clamp(0.5, 1.4);
    out[i] = 1 + (s - 1) * math.min(1.0, den[i] * 3);
  }
  return out;
}

/// Under new shoes, the person's own feet and shoes (below the ankles, not under new clothes or
/// their own trousers) are replaced by the floor beside them: each row is filled across from the
/// nearest floor on its left to the nearest on its right.
/// Returns where it filled (null when it changed nothing).
Uint8List? hideOldFeet(Uint8List out, int w, int h, Uint8List clothes, List<V2> j, Uint8List owner, Float32List covered) {
  final shin = ((j[jRA] - j[jRK]).len + (j[jLA] - j[jLK]).len) / 2;
  if (shin < 4) return null;
  final floor = floorOf(w, h, clothes, j) ?? math.max(j[jRA].y, j[jLA].y) + 0.27 * shin;
  final top = (math.min(j[jRA].y, j[jLA].y) + 0.08 * shin).floor();
  final bottom = math.min(h - 1, (floor + 0.06 * shin).ceil());
  final x0 = math.max(0, (math.min(j[jRA].x, j[jLA].x) - 0.6 * shin).floor());
  final x1 = math.min(w - 1, (math.max(j[jRA].x, j[jLA].x) + 0.6 * shin).ceil());
  // each foot from a little below its own ankle (one foot can stand forward of the other: its
  // bare shin must not go); never under a new piece, even its soft edge
  final midX = (j[jRA].x + j[jLA].x) / 2, leftIsR = j[jRA].x <= j[jLA].x;
  double startY(int x) => ((x <= midX) == leftIsR ? j[jRA].y : j[jLA].y) + 0.08 * shin;
  bool foot(int i) {
    if (clothes[i * 4 + 2] <= 127 || clothes[i * 4 + 1] > 127 || clothes[i * 4] > 127 || owner[i] != 0 || covered[i] > 0.05) return false;
    return i ~/ w >= startY(i % w);
  }

  bool ground(int i) => clothes[i * 4 + 2] <= 127 && owner[i] == 0;
  // only on a plain floor (a studio floor, carpet): on paving or a patterned rug, filling in would
  // smear, and the old shoes are better left
  final lum = <double>[];
  for (var y = math.max(0, top); y <= bottom; y += 2) {
    for (var x = x0; x <= x1; x += 2) {
      final i = y * w + x;
      if (ground(i)) lum.add(_luma(out, i));
    }
  }
  if (lum.length < 40) return null;
  final mean = lum.reduce((a, b) => a + b) / lum.length;
  final sd = math.sqrt(lum.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / lum.length);
  if (sd > 14) return null;
  final src = Uint8List.fromList(out);
  final filled = Float32List(w * h);
  var rows = 0, rowsFilled = 0;
  for (var y = math.max(0, top); y <= bottom; y++) {
    var x = x0;
    while (x <= x1) {
      if (!foot(y * w + x)) {
        x++;
        continue;
      }
      final a = x;
      while (x <= x1 && (foot(y * w + x) || (clothes[(y * w + x) * 4 + 2] > 127 && owner[y * w + x] != 0))) {
        x++;
      }
      final b = x - 1; // a..b: feet (and new pieces) on this row
      // the floor on each side, a little way out (the edge of the matte is mixed)
      int? left, right;
      for (var k = a - 2; k >= math.max(0, a - (0.8 * shin).round()); k--) {
        if (ground(y * w + k)) {
          left = k;
          break;
        }
      }
      for (var k = b + 2; k <= math.min(w - 1, b + (0.8 * shin).round()); k++) {
        if (ground(y * w + k)) {
          right = k;
          break;
        }
      }
      rows++;
      if (left == null && right == null) continue;
      rowsFilled++;
      for (var xx = a; xx <= b; xx++) {
        final i = y * w + xx;
        if (!foot(i)) continue;
        final t = left == null || right == null ? 0.0 : (xx - left) / (right - left);
        for (var c = 0; c < 3; c++) {
          final l = left == null ? src[(y * w + right!) * 4 + c] : src[(y * w + left) * 4 + c];
          final r = right == null ? l : src[(y * w + right) * 4 + c];
          out[i * 4 + c] = (l * (1 - t) + r * t).round();
        }
        filled[i] = 1;
      }
    }
  }
  // most rows found floor on a side, or nothing is changed (feet on a step, a board, a box)
  if (rows == 0 || rowsFilled < 0.7 * rows) {
    out.setAll(0, src);
    return null;
  }
  // each row was filled on its own: soften across rows, so no streaks show (filled pixels only,
  // averaged over their filled neighbours)
  final sigma = math.max(1.0, 0.05 * shin);
  final weight = gaussBlur(filled, w, h, sigma);
  for (var c = 0; c < 3; c++) {
    final ch = Float32List(w * h);
    for (var i = 0; i < w * h; i++) {
      if (filled[i] != 0) ch[i] = out[i * 4 + c].toDouble();
    }
    final blur = gaussBlur(ch, w, h, sigma);
    for (var i = 0; i < w * h; i++) {
      if (filled[i] != 0 && weight[i] > 0.05) out[i * 4 + c] = (blur[i] / weight[i]).round().clamp(0, 255);
    }
  }
  final mask = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    if (filled[i] != 0) mask[i] = 1;
  }
  return mask;
}

/// How loose the top in a try-on photo is: its width across the middle of the torso against the
/// shoulders' (a fitted tee is about 1.2; a big hoodie or an open coat well over 1.6). Null when
/// there is no top to measure. [clothes] is the photo's clothes map (see [ComposeJob.clothes]).
double? topLooseness(int w, int h, Uint8List clothes, List<V2> j) {
  final f = BodyFrame(j);
  final widths = <double>[];
  final cx = f.ms.x;
  for (final t in const [0.4, 0.5, 0.6, 0.7, 0.8]) {
    final y = (f.ms.y + (f.mh.y - f.ms.y) * t).round();
    if (y < 0 || y >= h) continue;
    // the outermost top pixels on this row within reach of the body (crossed arms in front of
    // the middle do not split it; a bag or another person further out is not counted)
    final lo = math.max(0, (cx - 1.3 * f.shW).floor()), hi = math.min(w - 1, (cx + 1.3 * f.shW).ceil());
    int? x0, x1;
    for (var x = lo; x <= hi; x++) {
      if (clothes[(y * w + x) * 4] > 127) {
        x0 ??= x;
        x1 = x;
      }
    }
    if (x0 == null || x1! - x0 < 0.5 * f.shW) continue;
    widths.add((x1 - x0 + 1) / f.shW);
  }
  if (widths.length < 3) return null;
  widths.sort();
  return widths[widths.length ~/ 2];
}

/// Distance from [p] to the segment a-b, and how far along it (0..1) the nearest point is.
(double, double) _seg(double px, double py, V2 a, V2 b) {
  final abx = b.x - a.x, aby = b.y - a.y;
  final l2 = abx * abx + aby * aby;
  final t = l2 < 1e-9 ? 0.0 : (((px - a.x) * abx + (py - a.y) * aby) / l2).clamp(0.0, 1.0);
  final dx = px - (a.x + abx * t), dy = py - (a.y + aby * t);
  return (math.sqrt(dx * dx + dy * dy), t);
}

/// [composeTryOn], and whether the person's own top shows where a new top leaves them bare.
(Uint8List, bool) composeTryOnNoting(ComposeJob job) {
  final out = composeTryOn(job);
  return (out, job.ownTopShows);
}

Uint8List composeTryOn(ComposeJob job) {
  final w = job.w, h = job.h, n = w * h;
  final out = Uint8List.fromList(job.photo);
  final clothes = job.clothes;
  final j = jointsFromList(job.joints);
  final f = BodyFrame(j);
  final shade = clothes == null ? null : bodyShading(w, h, job.photo, clothes);
  // under an outer layer, a top's sleeves are inside the outer layer's sleeves: whatever of them
  // would show beside the arm is hidden
  final outers = job.layers.where((l) => l.kind == kindOuter).toList();
  if (outers.isNotEmpty) {
    // rows the outer layer spans: an inner top shows only inside it (an open front), and below it
    final ol = Int32List(h)..fillRange(0, h, 1 << 30), or = Int32List(h)..fillRange(0, h, -1);
    for (final o in outers) {
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (o.rgba[(y * w + x) * 4 + 3] > 127) {
            if (x < ol[y]) ol[y] = x;
            if (x > or[y]) or[y] = x;
          }
        }
      }
    }
    for (final l in job.layers.where((l) => l.kind == kindTop)) {
      for (var y = 0; y < h; y++) {
        if (or[y] < 0) continue;
        for (var x = 0; x < w; x++) {
          if (x >= ol[y] && x <= or[y]) continue;
          l.rgba[(y * w + x) * 4 + 3] = 0;
        }
      }
    }
    for (final l in job.layers.where((l) => l.kind == kindTop)) {
      for (final (side, sh, el, wr) in const [(0, jLS, jLE, jLW), (1, jRS, jRE, jRW)]) {
        if (!outers.any((o) => o.sleeve[side] > 0)) continue;
        final s = j[sh], e = j[el], wv = j[wr];
        final upper = (e - s).len;
        if (upper < 2) continue;
        final r = 0.6 * upper, half = (j[jLS] - j[jRS]).len / 2;
        final x0 = math.min(s.x, math.min(e.x, wv.x)) - r, x1 = math.max(s.x, math.max(e.x, wv.x)) + r;
        final y0 = math.min(s.y, math.min(e.y, wv.y)) - r, y1 = math.max(s.y, math.max(e.y, wv.y)) + r;
        for (var y = math.max(0, y0.floor()); y < math.min(h, y1.ceil()); y++) {
          for (var x = math.max(0, x0.floor()); x < math.min(w, x1.ceil()); x++) {
            final i = y * w + x;
            if (l.rgba[i * 4 + 3] == 0) continue;
            if (outers.any((o) => o.rgba[i * 4 + 3] > 127)) continue;
            // only out to the side of the shoulder, never the front of the body
            final lateral = (V2(x + .5, y + .5) - f.ms).dot(f.across) * (side == 0 ? 1 : -1);
            if (lateral < 0.85 * half) continue;
            final d = math.min(_seg(x + .5, y + .5, s, e).$1, _seg(x + .5, y + .5, e, wv).$1);
            if (d < r) l.rgba[i * 4 + 3] = 0;
          }
        }
      }
    }
  }
  // 1. layers over the photo, in order; remember which layer is on top at each pixel
  final owner = Uint8List(n); // layer index + 1
  final topAlpha = Float32List(n), allAlpha = Float32List(n);
  for (var li = 0; li < job.layers.length; li++) {
    final l = job.layers[li], px = l.rgba;
    for (var i = 0; i < n; i++) {
      final a = px[i * 4 + 3];
      if (a == 0) continue;
      final af = a / 255;
      final s = shade == null ? 1.0 : math.pow(shade[i], 0.75).toDouble();
      for (var c = 0; c < 3; c++) {
        final p = px[i * 4 + c].toDouble();
        // shadow darkens; light only lifts toward white (so light fabrics keep their detail)
        final v = (s <= 1 ? p * s : p + (255 - p) * (s - 1) * 0.6).clamp(0.0, 255.0);
        out[i * 4 + c] = (out[i * 4 + c] * (1 - af) + v * af).round();
      }
      if (a > 127) owner[i] = li + 1;
      allAlpha[i] = math.max(allAlpha[i], af);
      if (isTopKind(l.kind)) topAlpha[i] = math.max(topAlpha[i], af);
    }
  }
  if (job.layers.isEmpty) {
    if (job.plain && clothes != null) plainBackground(out, w, h, clothes, j, allAlpha);
    return out;
  }
  // the person's own shoes, where new ones are put on: the floor instead
  final floorFilled = clothes != null && job.layers.any((l) => l.kind == kindShoes) ? hideOldFeet(out, w, h, clothes, j, owner, allAlpha) : null;
  // where a bare arm will be drawn (2b): nothing else covers it
  final armZone = clothes == null ? null : bareArmZone(job, owner, j, f);
  // 2. the clothes in the photo still showing next to a new garment: continue that garment over them
  if (clothes != null) {
    final shY = math.min(j[jLS].y, j[jRS].y) - 0.12 * f.torso;
    // a thin sliver at a garment's edge is filled; anything wider is left (it would look made up)
    final edgeTop = math.max(2, (0.22 * f.shW).round()), edgeBottom = math.max(2, (0.08 * f.shW).round());
    final armpitY = (j[jLS].y + j[jRS].y) / 2 + 0.3 * ((j[jLH].y + j[jRH].y) / 2 - (j[jLS].y + j[jRS].y) / 2);
    final holeMax = (0.35 * f.shW).round();
    // below the crotch, the space between trouser legs stays open
    final crotchY = (j[jLH].y + j[jRH].y) / 2 + 0.15 * ((j[jLK].y + j[jRK].y) / 2 - (j[jLH].y + j[jRH].y) / 2);
    final src = Uint8List.fromList(out);
    bool old(int i) => owner[i] == 0 && (clothes[i * 4] > 127 || clothes[i * 4 + 1] > 127) && (armZone == null || armZone.arm[i] == 0);
    void copy(int to, int from) {
      out[to * 4] = src[from * 4];
      out[to * 4 + 1] = src[from * 4 + 1];
      out[to * 4 + 2] = src[from * 4 + 2];
    }

    final filled = Uint8List(n);
    final allBefore = Float32List.fromList(allAlpha), topBefore = Float32List.fromList(topAlpha);
    for (var y = math.max(0, shY.floor()); y < h; y++) {
      final row = y * w;
      var x = 0;
      while (x < w) {
        if (!old(row + x)) {
          x++;
          continue;
        }
        final x0 = x;
        while (x < w && old(row + x)) {
          x++;
        }
        final x1 = x - 1; // the run x0..x1
        // (only clothes are continued over old clothes: never shoes or a bag)
        var lo = x0 > 0 ? owner[row + x0 - 1] : 0, hi = x1 < w - 1 ? owner[row + x1 + 1] : 0;
        if (lo != 0 && !isClothesKind(job.layers[lo - 1].kind)) lo = 0;
        if (hi != 0 && !isClothesKind(job.layers[hi - 1].kind)) hi = 0;
        if (lo == 0 && hi == 0) continue;
        final len = x1 - x0 + 1;
        if (lo == 0 || hi == 0) {
          final kind = job.layers[(lo == 0 ? hi : lo) - 1].kind;
          if (len > (kind == kindBottom ? edgeBottom : edgeTop)) continue;
          // a top's open side only along the body, below the armpit (by the shoulder the old
          // clothes' edge does not follow the garment's, and a fill there looks like a block)
          if (kind != kindBottom && y < armpitY) continue;
        } else {
          if (len > holeMax) continue;
          if (lo == hi && job.layers[lo - 1].kind == kindBottom && y > crotchY) continue;
        }
        final mid = lo != 0 && hi != 0 ? (x0 + x1) ~/ 2 : (lo != 0 ? x1 : x0 - 1);
        for (var xx = x0; xx <= x1; xx++) {
          final fromLeft = lo != 0 && xx <= mid;
          final edge = fromLeft ? x0 - 1 : x1 + 1, layer = fromLeft ? lo : hi;
          // mirror about the garment's edge; fall back to the edge pixel
          var s = 2 * edge - xx;
          if (s < 0 || s >= w || owner[row + s] != layer) s = edge;
          copy(row + xx, row + s);
          filled[row + xx] = 1;
          owner[row + xx] = layer;
          allAlpha[row + xx] = 1;
          if (isTopKind(job.layers[layer - 1].kind)) topAlpha[row + xx] = 1;
        }
      }
    }
    // a fill only a row or three tall is a stray streak (a row or two happened to qualify): undo
    // it. (Measured on each filled piece as a whole: a thin sliver along a slanted edge is tall.)
    final pieces = components(filled, w, h);
    for (var i = 0; i < n; i++) {
      final l = pieces.labels[i];
      if (l == 0 || pieces.y1[l] - pieces.y0[l] + 1 >= 4) continue;
      out[i * 4] = src[i * 4];
      out[i * 4 + 1] = src[i * 4 + 1];
      out[i * 4 + 2] = src[i * 4 + 2];
      owner[i] = 0;
      allAlpha[i] = allBefore[i];
      topAlpha[i] = topBefore[i];
    }
  }
  // 2a. the person's own top hanging a little below a new top's hem: the hem comes down over it
  if (clothes != null) _hemDown(out, job, owner, allAlpha, topAlpha, j, f, armZone);
  // 2b. the person's own sleeves where the new top leaves the arm bare: a bare arm instead
  if (armZone != null) paintBareArms(out, job, owner, allAlpha, armZone, f);
  // 2c. the person's own top showing over a wide part of the body a new top leaves bare (above
  // a strapless top, below a crop top): noted, so the person can be told. (Only under a new top:
  // an open jacket over the person's own top is meant to show it.) A tenth of the torso's box is
  // more than an old collar or the edge by a strap.
  if (clothes != null && job.layers.any((l) => l.kind == kindTop) && ownTopShowing(job, owner, j, f, armZone) > 0.1) job.ownTopShows = true;
  // 3. hands, and arms below a sleeve, in front of the clothes (each garment's own sleeve)
  final front = Float32List(n);
  for (final (side, sh, el, wr) in const [(0, jLS, jLE, jLW), (1, jRS, jRE, jRW)]) {
    final s = j[sh], e = j[el], wv = j[wr];
    final upper = (e - s).len, fore = (wv - e).len;
    if (fore < 2 || upper < 2) continue;
    final hand = wv + (wv - e) * 0.55;
    final r = 0.26 * fore;
    final total = upper + fore + (hand - wv).len;
    final x0 = [s.x, e.x, wv.x, hand.x].reduce(math.min) - r, x1 = [s.x, e.x, wv.x, hand.x].reduce(math.max) + r;
    final y0 = [s.y, e.y, wv.y, hand.y].reduce(math.min) - r, y1 = [s.y, e.y, wv.y, hand.y].reduce(math.max) + r;
    for (var y = math.max(0, y0.floor()); y < math.min(h, y1.ceil()); y++) {
      for (var x = math.max(0, x0.floor()); x < math.min(w, x1.ceil()); x++) {
        final i = y * w + x;
        if (owner[i] == 0) continue;
        final p = job.photo;
        if (!isSkin(p[i * 4], p[i * 4 + 1], p[i * 4 + 2])) continue;
        if (clothes != null && clothes[i * 4 + 2] < 100) continue; // not the person
        // nearest point on the arm, as a distance from the shoulder
        final (d1, t1) = _seg(x + .5, y + .5, s, e);
        final (d2, t2) = _seg(x + .5, y + .5, e, wv);
        final (d3, t3) = _seg(x + .5, y + .5, wv, hand);
        double along;
        double d;
        if (d1 <= d2 && d1 <= d3) {
          d = d1;
          along = t1 * upper;
        } else if (d2 <= d3) {
          d = d2;
          along = upper + t2 * fore;
        } else {
          d = d3;
          along = upper + fore + t3 * (hand - wv).len;
        }
        final handPart = along >= upper + fore * 0.95;
        if (d > (handPart ? r * 1.25 : r)) continue;
        final layer = job.layers[owner[i] - 1];
        if (layer.kind == kindWrist) continue; // a bangle or watch is on the arm, not behind it
        // over bottoms only the hands come forward; over a top whatever its sleeve leaves bare
        // (from a third of the way down the upper arm when it has none)
        final reach = layer.sleeve[side] <= 0 ? 0.3 * upper : layer.sleeve[side] + 0.06 * upper;
        final inFront = layer.kind == kindBottom || layer.kind == kindShoes ? handPart : along > reach && along <= total;
        if (!inFront) continue;
        front[i] = 1;
      }
    }
  }
  // skin found by colour is patchy (dim light, hair, shadows): close the small holes, so the arm
  // is whole and not half see-through; then feather its edge
  final r = math.max(2, (0.008 * h).round());
  final solid = closeMask(Uint8List.fromList([for (final v in front) v > 0 ? 1 : 0]), w, h, r);
  // (a bangle or watch stays on top of the arm: never filled over, nor feathered into)
  bool onWrist(int i) => owner[i] != 0 && job.layers[owner[i] - 1].kind == kindWrist;
  for (var i = 0; i < n; i++) {
    // (only where a garment is on top, and only the person: the closing does not reach the room)
    if (solid[i] != 0 && front[i] == 0 && owner[i] != 0 && !onWrist(i) && (clothes == null || clothes[i * 4 + 2] > 100)) front[i] = 1;
  }
  final soft = gaussBlur(front, w, h, math.max(0.8, 0.0012 * h));
  for (var i = 0; i < n; i++) {
    if (onWrist(i)) continue;
    final a = front[i] > 0 ? math.max(soft[i], 0.75) : (owner[i] != 0 ? soft[i] * 0.8 : 0.0);
    if (a <= 0.01) continue;
    final p = job.photo;
    for (var c = 0; c < 3; c++) {
      out[i * 4 + c] = (out[i * 4 + c] * (1 - a) + p[i * 4 + c] * a).round();
    }
    if (front[i] > 0) {
      allAlpha[i] = 0;
      topAlpha[i] = 0;
      owner[i] = 0;
    }
  }
  // 4. soft shadows: under every garment's edge, and of tops on bottoms
  final sig = math.max(1.5, 0.006 * h), drop = math.max(1, (0.004 * h).round());
  final sAll = gaussBlur(allAlpha, w, h, sig), sTop = gaussBlur(topAlpha, w, h, sig);
  for (var y = drop; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x, k = i - drop * w;
      if (front[i] > 0) continue; // an arm in front is not shaded by what is behind it
      var dark = 0.0;
      if (allAlpha[i] < 0.5) dark = 0.24 * sAll[k] * (1 - allAlpha[i]);
      if (topAlpha[i] < 0.5 && owner[i] != 0) dark = math.max(dark, 0.2 * sTop[k]);
      if (dark <= 0.003) continue;
      for (var c = 0; c < 3; c++) {
        out[i * 4 + c] = (out[i * 4 + c] * (1 - dark)).round();
      }
    }
  }
  if (job.plain && clothes != null) plainBackground(out, w, h, clothes, j, allAlpha, floorFilled);
  return out;
}

/// Below a new top, the person's own top showing for a short way (it hangs lower on one side, or
/// is a little longer): the new top's hem is continued down over it (mirrored up from the hem),
/// in the body's middle only (not beside it, where the arms are). Longer old tops are left.
void _hemDown(Uint8List out, ComposeJob job, Uint8List owner, Float32List allAlpha, Float32List topAlpha, List<V2> j, BodyFrame f, BareArmZone? arms) {
  final w = job.w, h = job.h, clothes = job.clothes!;
  final maxLen = (0.15 * f.torso).round();
  final cx = (j[jLH].x + j[jRH].x) / 2, half = 0.9 * f.shW;
  final src = Uint8List.fromList(out);
  final grown = Uint8List(w * h);
  final ownerBefore = Uint8List.fromList(owner), allBefore = Float32List.fromList(allAlpha), topBefore = Float32List.fromList(topAlpha);
  for (var x = math.max(0, (cx - half).floor()); x < math.min(w, (cx + half).ceil()); x++) {
    // the lowest pixel of a new top in this column
    var hem = -1, layer = 0;
    for (var y = h - 1; y >= 0; y--) {
      final o = owner[y * w + x];
      if (o != 0 && isTopKind(job.layers[o - 1].kind)) {
        hem = y;
        layer = o;
        break;
      }
    }
    if (hem < 0 || hem < (j[jLS].y + j[jRS].y) / 2) continue;
    var end = hem + 1;
    while (end < h && end - hem <= maxLen + 1) {
      final i = end * w + x;
      if (owner[i] != 0 || clothes[i * 4] <= 127 || (arms != null && arms.arm[i] != 0)) break;
      end++;
    }
    final len = end - hem - 1;
    if (len <= 0 || len > maxLen) continue; // nothing there, or a long old top: leave it
    for (var y = hem + 1; y < end; y++) {
      var sy = 2 * hem + 1 - y;
      if (sy < 0 || owner[sy * w + x] != layer) sy = hem;
      final i = y * w + x, k = sy * w + x;
      out[i * 4] = src[k * 4];
      out[i * 4 + 1] = src[k * 4 + 1];
      out[i * 4 + 2] = src[k * 4 + 2];
      owner[i] = layer;
      allAlpha[i] = 1;
      topAlpha[i] = 1;
      grown[i] = 1;
    }
  }
  // a hem grown down in only a few columns is a stray tail: undo it
  final minWidth = math.max(4, (0.08 * f.shW).round());
  final parts = components(grown, w, h);
  for (var i = 0; i < w * h; i++) {
    final l = parts.labels[i];
    if (l == 0 || parts.x1[l] - parts.x0[l] + 1 >= minWidth) continue;
    out[i * 4] = src[i * 4];
    out[i * 4 + 1] = src[i * 4 + 1];
    out[i * 4 + 2] = src[i * 4 + 2];
    owner[i] = ownerBefore[i];
    allAlpha[i] = allBefore[i];
    topAlpha[i] = topBefore[i];
  }
}

/// The person's skin colour, from the skin they show: their hands, else the lower middle of the
/// face (never the hair around it); the sample of middle brightness, so one colour is picked
/// whole. Null if too little skin shows to be sure.
List<double>? skinColour(int w, int h, Uint8List photo, Uint8List clothes, List<V2> j) {
  final f = BodyFrame(j);
  List<List<int>> sample(V2 c, double r) {
    final out = <List<int>>[];
    for (var y = math.max(0, (c.y - r).round()); y < math.min(h, (c.y + r).round()); y++) {
      for (var x = math.max(0, (c.x - r).round()); x < math.min(w, (c.x + r).round()); x++) {
        if ((x - c.x) * (x - c.x) + (y - c.y) * (y - c.y) > r * r) continue;
        final i = y * w + x;
        if (clothes[i * 4 + 2] < 128 || clothes[i * 4] > 127 || clothes[i * 4 + 1] > 127) continue;
        final cr = photo[i * 4], cg = photo[i * 4 + 1], cb = photo[i * 4 + 2];
        if (isSkin(cr, cg, cb)) out.add([cr, cg, cb]);
      }
    }
    return out;
  }

  final hands = <List<int>>[];
  for (final (el, wr) in const [(jLE, jLW), (jRE, jRW)]) {
    final fore = (j[wr] - j[el]).len;
    if (fore < 2) continue;
    hands.addAll(sample(j[wr] + (j[wr] - j[el]) * 0.35, 0.3 * fore));
  }
  final face = sample(f.ms + f.dn * (-0.42 * f.torso), 0.16 * f.shW);
  final use = hands.length >= 30 ? hands : (face.length >= 30 ? face : null);
  if (use == null) return null;
  use.sort((p, q) => (p[0] * 299 + p[1] * 587 + p[2] * 114).compareTo(q[0] * 299 + q[1] * 587 + q[2] * 114));
  final m = use[use.length ~/ 2];
  return [m[0].toDouble(), m[1].toDouble(), m[2].toDouble()];
}

/// Where a bare arm will be drawn (see [paintBareArms]): worked out before the old clothes are
/// covered, so nothing else paints over it.
class BareArmZone {
  final Float32List arm; // 1 where the arm goes
  final Float32List round; // 1 down the middle of the arm, 0 at its edge (an arm is round)
  final List<double> skin;
  BareArmZone(this.arm, this.round, this.skin);
}

/// Where a new top leaves the arm bare but the person's own top has a longer sleeve: the arm
/// there, within its own width (what of the old sleeve is wider than the arm stays). Null when
/// there is none, or the person's skin colour cannot be told.
BareArmZone? bareArmZone(ComposeJob job, Uint8List owner, List<V2> j, BodyFrame f) {
  final w = job.w, h = job.h, clothes = job.clothes!, photo = job.photo;
  final tops = job.layers.where((l) => isTopKind(l.kind)).toList();
  if (tops.isEmpty) return null;
  final skin = skinColour(w, h, photo, clothes, j);
  if (skin == null) return null;
  final arm = Float32List(w * h), round = Float32List(w * h);
  var any = false;
  for (final (side, sh, el, wr) in const [(0, jLS, jLE, jLW), (1, jRS, jRE, jRW)]) {
    // the longest new sleeve on this arm: the arm is bare beyond it
    final reach = tops.map((l) => l.sleeve[side]).reduce(math.max);
    final s = j[sh], e = j[el], wv = j[wr];
    final upper = (e - s).len, fore = (wv - e).len;
    if (upper < 4 || fore < 4) continue;
    final ru = 0.17 * f.shW, rf = 0.14 * f.shW;
    final pts = <int>[];
    final x0 = math.min(s.x, math.min(e.x, wv.x)) - ru, x1 = math.max(s.x, math.max(e.x, wv.x)) + ru;
    final y0 = math.min(s.y, math.min(e.y, wv.y)) - ru, y1 = math.max(s.y, math.max(e.y, wv.y)) + ru;
    for (var y = math.max(0, y0.floor()); y < math.min(h, y1.ceil()); y++) {
      for (var x = math.max(0, x0.floor()); x < math.min(w, x1.ceil()); x++) {
        final i = y * w + x;
        if (owner[i] != 0 || clothes[i * 4] <= 127) continue; // a new garment, or not the old top
        final (d1, t1) = _seg(x + .5, y + .5, s, e);
        final (d2, t2) = _seg(x + .5, y + .5, e, wv);
        final upperPart = d1 <= d2;
        final along = upperPart ? t1 * upper : upper + t2 * fore;
        if ((upperPart ? d1 > ru : d2 > rf) || along <= reach + 0.03 * upper) continue;
        final q = (upperPart ? d1 / ru : d2 / rf).clamp(0.0, 1.0);
        round[i] = math.sqrt(1 - q * q);
        pts.add(i);
      }
    }
    if (pts.length < 20) continue;
    for (final i in pts) {
      arm[i] = 1;
    }
    any = true;
  }
  return any ? BareArmZone(arm, round, skin) : null;
}

/// How much of the body a new top leaves bare where the person's own top still shows in the
/// photo (above a strapless top or round a cami's straps, below a crop top), as a share of the
/// torso's box: within the body's own outline (an old top looser than the body is another
/// matter) and outside the arms ([arms]: drawn bare). Only wide parts count: an old collar inside
/// a V-neck or a strip by a strap reads as layering. Such parts are not drawn as bare skin (one
/// skin colour over a chest looks painted on, and so does it over a collar); the person is told
/// their own top shows. Worked out after the new garments are continued over thin slivers of the
/// old ones.
double ownTopShowing(ComposeJob job, Uint8List owner, List<V2> j, BodyFrame f, BareArmZone? arms) {
  final w = job.w, h = job.h, clothes = job.clothes!;
  final t = f.torso, sw = f.shW;
  // the body's half-width down from the shoulder line (d, as a share of the torso): the neck,
  // the slope to the shoulders, the shoulder caps, under the arms, the waist, the hips
  const ds = [-0.16, -0.05, 0.0, 0.3, 0.65, 1.0, 1.08];
  final hws = [0.2 * sw, 0.45 * sw, 0.56 * sw, 0.5 * sw, 0.42 * sw, math.max(0.45 * sw, 0.5 * f.waistW), math.max(0.45 * sw, 0.5 * f.waistW)];
  double half(double d) {
    if (d <= ds.first || d >= ds.last) return -1;
    for (var k = 1; k < ds.length; k++) {
      if (d <= ds[k]) return hws[k - 1] + (hws[k] - hws[k - 1]) * (d - ds[k - 1]) / (ds[k] - ds[k - 1]);
    }
    return -1;
  }

  final dn = f.dn, ax = f.across;
  // the body's middle drifts from between the shoulders to between the hips
  final drift = (f.mh - f.ms).dot(ax);
  final shows = Uint8List(w * h);
  var count = 0;
  final corners = [for (final d in [ds.first, ds.last]) for (final a in [-0.6 * f.waistW - sw, 0.6 * f.waistW + sw]) f.ms + dn * (d * t) + ax * a];
  final x0 = corners.map((c) => c.x).reduce(math.min), x1 = corners.map((c) => c.x).reduce(math.max);
  final y0 = corners.map((c) => c.y).reduce(math.min), y1 = corners.map((c) => c.y).reduce(math.max);
  for (var y = math.max(0, y0.floor()); y < math.min(h, y1.ceil()); y++) {
    for (var x = math.max(0, x0.floor()); x < math.min(w, x1.ceil()); x++) {
      final i = y * w + x;
      if (owner[i] != 0 || clothes[i * 4] <= 127) continue; // a new garment, or not the old top
      if (arms != null && arms.arm[i] != 0) continue;
      final p = V2(x + .5, y + .5) - f.ms;
      final d = p.dot(dn) / t;
      final hw = half(d);
      if (hw <= 0 || (p.dot(ax) - drift * d.clamp(0.0, 1.0)).abs() >= hw) continue;
      shows[i] = 1;
      count++;
    }
  }
  if (count == 0) return 0;
  // wide parts only: those with anything left after wearing them away by r
  final core = erode(shows, w, h, math.max(2.0, 0.07 * sw)), parts = components(shows, w, h);
  final wide = Uint8List(parts.n);
  for (var i = 0; i < w * h; i++) {
    if (core[i] != 0) wide[parts.labels[i]] = 1;
  }
  var area = 0;
  for (var i = 0; i < w * h; i++) {
    if (shows[i] != 0 && wide[parts.labels[i]] != 0) area++;
  }
  return area / math.max(1.0, sw * t);
}

/// Draw the bare arm: the person's skin colour, shaded by the light on the sleeve it replaces
/// (its broad light only, so a sleeve's stripes or print do not show), round, with a soft edge.
void paintBareArms(Uint8List out, ComposeJob job, Uint8List owner, Float32List allAlpha, BareArmZone z, BodyFrame f) {
  final w = job.w, h = job.h, clothes = job.clothes!, photo = job.photo, n = w * h;
  final lum = Float32List(n);
  var sum = 0.0, cnt = 0;
  for (var i = 0; i < n; i++) {
    if (z.arm[i] == 0) continue;
    lum[i] = _luma(photo, i);
    sum += lum[i];
    cnt++;
  }
  if (cnt == 0) return;
  final mean = math.max(8.0, sum / cnt);
  final sigma = math.max(1.5, 0.1 * f.shW);
  final num = gaussBlur(lum, w, h, sigma), den = gaussBlur(z.arm, w, h, sigma);
  final soft = gaussBlur(z.arm, w, h, math.max(0.8, 0.0012 * h));
  for (var i = 0; i < n; i++) {
    var a = z.arm[i] > 0 ? 1.0 : soft[i];
    if (a < 0.02 || owner[i] != 0 || clothes[i * 4] <= 127) continue;
    a *= 1 - allAlpha[i]; // keep a new garment's soft edge
    final light = den[i] > 0.05 ? num[i] / den[i] : mean;
    final shade = math.pow((light / mean).clamp(0.6, 1.35), 0.6) * (0.72 + 0.34 * z.round[i]);
    for (var c = 0; c < 3; c++) {
      final v = (z.skin[c] * shade).clamp(0.0, 255.0);
      out[i * 4 + c] = (out[i * 4 + c] * (1 - a) + v * a).round().clamp(0, 255);
    }
  }
}

/// A garment's main colours (Lab): from all of it except the far part of each arm, where a hand
/// or forearm may have come with the cutout.
List<List<double>> _palette(Uint8List rgba, int w, int h, List<V2> g) {
  final arms = [
    for (final (el, wr) in const [(jLE, jLW), (jRE, jRW)]) (g[el], g[wr] + (g[wr] - g[el]) * 0.6, 0.3 * (g[el] - g[el == jLE ? jLS : jRS]).len),
  ];
  final samples = <List<double>>[];
  final rnd = math.Random(7);
  for (var k = 0; k < 30000 && samples.length < 3000; k++) {
    final x = rnd.nextInt(w), y = rnd.nextInt(h);
    final i = y * w + x;
    if (rgba[i * 4 + 3] < 200) continue;
    if (arms.any((a) => _seg(x + .5, y + .5, a.$1, a.$2).$1 < a.$3)) continue;
    samples.add(rgbToLab(rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2]));
  }
  if (samples.length < 30) return const [];
  // k-means, 5 centres spread over the samples' lightness
  samples.sort((a, b) => a[0].compareTo(b[0]));
  var c = [for (var k = 0; k < 5; k++) samples[((k + 0.5) * samples.length / 5).floor()]];
  final lab = List<int>.filled(samples.length, 0);
  for (var it = 0; it < 10; it++) {
    for (var s = 0; s < samples.length; s++) {
      var best = 0;
      var bd = double.infinity;
      for (var k = 0; k < c.length; k++) {
        final d = _d2(samples[s], c[k]);
        if (d < bd) {
          bd = d;
          best = k;
        }
      }
      lab[s] = best;
    }
    c = [
      for (var k = 0; k < c.length; k++)
        () {
          final m = [0.0, 0.0, 0.0];
          var cnt = 0;
          for (var s = 0; s < samples.length; s++) {
            if (lab[s] != k) continue;
            cnt++;
            for (var q = 0; q < 3; q++) {
              m[q] += samples[s][q];
            }
          }
          return cnt == 0 ? c[k] : [m[0] / cnt, m[1] / cnt, m[2] / cnt];
        }(),
    ];
  }
  final counts = List<int>.filled(c.length, 0);
  for (final k in lab) {
    counts[k]++;
  }
  return [
    for (var k = 0; k < c.length; k++)
      if (counts[k] >= samples.length * 0.06) c[k],
  ];
}

double _d2(List<double> a, List<double> b) {
  final x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2];
  return x * x + y * y + z * z;
}

/// Take arms and hands out of a garment cut from a photo of someone wearing it ([wearer]: their
/// joints in cutout pixels). Walks down the middle of each arm from the shoulder; where the
/// garment's own colours stop (skin, a tattoo, a watch), whatever along the rest of the arm is not
/// the garment's colour is cleared, and bits of arm left floating are dropped. Gives up (changes
/// nothing) if that would take away a large part of the garment. Changes [rgba] in place and
/// returns how many pixels were cleared.
int clearWornArms(Uint8List rgba, int w, int h, List<V2> wearer, {void Function(String)? debug}) {
  final pal = _palette(rgba, w, h, wearer);
  debug?.call('palette ${pal.map((c) => c.map((v) => v.round()).toList()).toList()}');
  if (pal.isEmpty) return 0;
  const near = 20.0 * 20.0;
  final onPalCache = <int, bool>{};
  bool onPal(int i) => onPalCache.putIfAbsent(i, () {
    final l = rgbToLab(rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2]);
    for (final c in pal) {
      if (_d2(l, c) < near) return true;
    }
    return false;
  });
  var area = 0;
  for (var i = 0; i < w * h; i++) {
    if (rgba[i * 4 + 3] > 64) area++;
  }
  final before = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    before[i] = rgba[i * 4 + 3];
  }
  final zone = Uint8List(w * h); // where arm was cleared: floating bits here are arm, not garment
  var cleared = 0;
  for (final (sh, el, wr) in const [(jLS, jLE, jLW), (jRS, jRE, jRW)]) {
    final s = wearer[sh], e = wearer[el], wv = wearer[wr];
    final upper = (e - s).len, fore = (wv - e).len;
    if (upper < 6 || fore < 6) continue;
    final end = wv + (wv - e) * 0.6;
    final path = [s, e, wv, end];
    final lens = [upper, fore, (end - wv).len];
    final total = lens.reduce((a, b) => a + b);
    V2 at(double d) {
      for (var k = 0; k < 3; k++) {
        if (d <= lens[k] || k == 2) return path[k] + (path[k + 1] - path[k]) * (math.min(d, lens[k]) / lens[k]);
        d -= lens[k];
      }
      return end;
    }

    // the middle of the arm: a small window, so the body beside the arm does not count
    final rc = math.max(3.0, 0.08 * upper), step = 0.05 * upper;
    double? cut;
    var low = 0;
    for (var d = 0.35 * upper; d <= total; d += step) {
      final c = at(d);
      var g = 0, on = 0, n = 0;
      for (var y = (c.y - rc).floor(); y <= (c.y + rc).ceil(); y++) {
        for (var x = (c.x - rc).floor(); x <= (c.x + rc).ceil(); x++) {
          if ((x - c.x) * (x - c.x) + (y - c.y) * (y - c.y) > rc * rc) continue;
          n++;
          if (x < 0 || y < 0 || x >= w || y >= h) continue;
          final i = y * w + x;
          // (a half-clear arm still counts: cutouts often keep an arm faintly)
          if (rgba[i * 4 + 3] < 32) continue;
          g++;
          if (rgba[i * 4 + 3] >= 160 && onPal(i)) on++;
        }
      }
      debug?.call('arm $sh at ${d.toStringAsFixed(0)}/${total.toStringAsFixed(0)}: garment $g of $n, on $on');
      if (g < 0.3 * n) break; // the garment ends here: the arm was not cut out with it
      if (on < 0.4 * g) {
        if (++low >= 2) {
          cut = d - 2 * step;
          break;
        }
      } else {
        low = 0;
      }
    }
    if (cut == null) continue;
    final a = at(cut);
    final rr = 0.24 * upper;
    final pts = [a];
    var acc = 0.0;
    for (var k = 0; k < 3; k++) {
      acc += lens[k];
      if (acc > cut) pts.add(path[k + 1]);
    }
    final bx0 = pts.map((p) => p.x).reduce(math.min) - rr, bx1 = pts.map((p) => p.x).reduce(math.max) + rr;
    final by0 = pts.map((p) => p.y).reduce(math.min) - rr, by1 = pts.map((p) => p.y).reduce(math.max) + rr;
    // a hand can point any way from the wrist (into a pocket, across the body)
    final handR = 0.85 * fore;
    final hx0 = math.min(bx0, wv.x - handR), hx1 = math.max(bx1, wv.x + handR);
    final hy0 = math.min(by0, wv.y - handR), hy1 = math.max(by1, wv.y + handR);
    for (var y = math.max(0, hy0.floor()); y < math.min(h, hy1.ceil()); y++) {
      for (var x = math.max(0, hx0.floor()); x < math.min(w, hx1.ceil()); x++) {
        final i = y * w + x;
        var dist = double.infinity;
        for (var k = 0; k + 1 < pts.length; k++) {
          dist = math.min(dist, _seg(x + .5, y + .5, pts[k], pts[k + 1]).$1);
        }
        final nearHand = (x + .5 - wv.x) * (x + .5 - wv.x) + (y + .5 - wv.y) * (y + .5 - wv.y) < handR * handR;
        if (dist > rr && !(nearHand && cut <= upper + fore)) continue;
        zone[i] = 1;
        // the garment's own colour, solid, stays; a faint fringe along the arm does not
        if (rgba[i * 4 + 3] == 0 || (rgba[i * 4 + 3] >= 160 && onPal(i))) continue;
        rgba[i * 4 + 3] = 0;
        cleared++;
      }
    }
  }
  if (cleared == 0) return 0;
  // thin leftovers along the cleared arm (the rim of a tattoo, a shadow): an opening of the
  // garment there cuts them loose
  final upperLen = ((wearer[jLE] - wearer[jLS]).len + (wearer[jRE] - wearer[jRS]).len) / 2;
  final ro = math.max(2, (0.05 * upperLen).round());
  final solid = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    solid[i] = rgba[i * 4 + 3] > 64 ? 1 : 0;
  }
  final opened = dilate(erode(solid, w, h, ro), w, h, ro);
  for (var i = 0; i < w * h; i++) {
    if (zone[i] != 0 && rgba[i * 4 + 3] != 0 && opened[i] == 0) {
      rgba[i * 4 + 3] = 0;
      cleared++;
    }
  }
  // bits of arm left floating (ink, shadow): small pieces that are mostly inside the cleared arm
  final mask = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    mask[i] = rgba[i * 4 + 3] > 64 ? 1 : 0;
  }
  final comp = components(mask, w, h);
  var biggest = 0;
  for (var l = 1; l < comp.n; l++) {
    biggest = math.max(biggest, comp.area[l]);
  }
  final inZone = Int32List(comp.n);
  for (var i = 0; i < w * h; i++) {
    if (zone[i] != 0) inZone[comp.labels[i]]++;
  }
  for (var i = 0; i < w * h; i++) {
    final l = comp.labels[i];
    if (l == 0 || rgba[i * 4 + 3] == 0) continue;
    if (comp.area[l] < 0.15 * biggest && inZone[l] * 2 >= comp.area[l]) {
      rgba[i * 4 + 3] = 0;
      cleared++;
    }
  }
  if (cleared > 0.12 * area) {
    // that much is not an arm: leave the garment as it was
    for (var i = 0; i < w * h; i++) {
      rgba[i * 4 + 3] = before[i];
    }
    debug?.call('gave up: would clear $cleared of $area');
    return 0;
  }
  return cleared;
}
