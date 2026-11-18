// Where shoes and a bag go on a person in a try-on photo. They are not bent to the body like
// clothes: each is placed whole, at the feet or hanging from a hand, at a size taken from the body.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import '../engine/imageops.dart' show components, isSkin, rgbToLab;
import 'fit.dart';

/// One picture placed on the photo: the part of the cutout ([src]) drawn into [dst], flipped left
/// to right when [mirror].
class Placement {
  final Rect src, dst;
  final bool mirror;
  final double angle; // turned about the middle of [dst] (radians, clockwise)
  const Placement(this.src, this.dst, {this.mirror = false, this.angle = 0});
}

/// The pieces of a cutout (its separate parts, biggest first), as boxes.
List<(Rect, int)> _parts(GarmentMask m) {
  final comp = components(m.a, m.w, m.h);
  final out = <(Rect, int)>[];
  for (var l = 1; l < comp.n; l++) {
    if (comp.area[l] < 0.02 * m.w * m.h) continue;
    out.add((Rect.fromLTRB(comp.x0[l].toDouble(), comp.y0[l].toDouble(), comp.x1[l] + 1.0, comp.y1[l] + 1.0), comp.area[l]));
  }
  out.sort((a, b) => b.$2.compareTo(a.$2));
  if (out.isEmpty) {
    // nothing that big: a thin piece (a wire bangle, a fine chain) is still the piece
    var best = 0;
    for (var l = 1; l < comp.n; l++) {
      if (comp.area[l] > (best == 0 ? 0 : comp.area[best])) best = l;
    }
    if (best > 0 && comp.area[best] >= 20) {
      out.add((Rect.fromLTRB(comp.x0[best].toDouble(), comp.y0[best].toDouble(), comp.x1[best] + 1.0, comp.y1[best] + 1.0), comp.area[best]));
    }
  }
  return out;
}

/// Is the shoe in [r] pointing right (its toe, the lower end of a side view, on the right)?
bool _toeRight(GarmentMask m, Rect r) {
  int height(double t) {
    final x = (r.left + t * r.width).round().clamp(0, m.w - 1);
    var top = -1, bot = -1;
    for (var y = r.top.round(); y < r.bottom.round() && y < m.h; y++) {
      if (m.a[y * m.w + x] != 0) {
        if (top < 0) top = y;
        bot = y;
      }
    }
    return top < 0 ? 0 : bot - top;
  }

  return height(0.85) < height(0.15);
}

/// Where the feet meet the floor: the lowest row of the person (B channel of the photo's clothes
/// map) under each ankle, no further than a shin's length below it; the lower of the two (a
/// person stands on one floor). Null without the map, or when nothing is found.
double? floorOf(int w, int h, Uint8List clothes, List<V2> body) {
  final shin = ((body[jRA] - body[jRK]).len + (body[jLA] - body[jLK]).len) / 2;
  double? floor;
  for (final a in [body[jRA], body[jLA]]) {
    final x0 = math.max(0, (a.x - 0.35 * shin).floor()), x1 = math.min(w - 1, (a.x + 0.35 * shin).ceil());
    final yMax = math.min(h - 1, (a.y + shin).ceil());
    for (var y = yMax; y >= math.max(0, a.y.floor()); y--) {
      var n = 0;
      for (var x = x0; x <= x1; x++) {
        if (clothes[(y * w + x) * 4 + 2] > 127) n++;
      }
      if (n >= math.max(3, 0.12 * shin)) {
        floor = floor == null ? y.toDouble() : math.max(floor, y.toDouble());
        break;
      }
    }
  }
  return floor;
}

/// The shoes, one at each foot. A cutout of a pair gives each foot its own shoe; a single shoe is
/// used for both, flipped so both toes point outward (as a person stands facing the camera).
/// [floor]: where the feet meet the floor (see [floorOf]), when known; else it is guessed from the
/// ankles (the lower one: the pose finder can put an unsure ankle too high).
List<Placement> shoePlacements(GarmentMask m, List<V2> body, {double? floor}) {
  final parts = _parts(m);
  if (parts.isEmpty) return const [];
  // the person's right foot is on the photo's left
  final feet = [body[jRA], body[jLA]];
  final shin = ((body[jRA] - body[jRK]).len + (body[jLA] - body[jLK]).len) / 2;
  if (shin < 4) return const [];
  List<(Rect, bool)> shoes; // per foot (photo-left first): the part, and whether to flip it
  if (parts.length >= 2 && parts[1].$2 >= 0.4 * parts[0].$2) {
    final two = [parts[0].$1, parts[1].$1]..sort((a, b) => a.center.dx.compareTo(b.center.dx));
    shoes = [(two[0], false), (two[1], false)];
  } else {
    final r = parts[0].$1;
    if (r.width / r.height < 1.4) {
      // one part about as wide as tall: a pair seen from above or the front, touching; halve it
      final mid = r.left + r.width / 2;
      shoes = [(Rect.fromLTRB(r.left, r.top, mid, r.bottom), false), (Rect.fromLTRB(mid, r.top, r.right, r.bottom), false)];
    } else {
      // one shoe from the side: toes outward on both feet
      final right = _toeRight(m, r);
      shoes = [(r, right), (r, !right)];
    }
  }
  final ground = math.max(floor ?? 0, math.max(feet[0].y, feet[1].y) + 0.27 * shin);
  // the feet at least a foot's width apart (an unsure ankle can sit on the other leg)
  var x0 = feet[0].x, x1 = feet[1].x;
  final gap = 0.62 * shin, mid = (x0 + x1) / 2;
  if (x1 - x0 < gap) {
    x0 = mid - gap / 2;
    x1 = mid + gap / 2;
  }
  final out = <Placement>[];
  for (var k = 0; k < 2; k++) {
    final (r, flip) = shoes[k];
    final side = r.width / r.height > 1.6; // seen from the side: longer than tall
    double w, h;
    if (side) {
      // a shoe photographed from the side, on a person facing the camera: seen foreshortened,
      // shorter and a little taller than its side view
      w = 0.56 * shin;
      h = math.min(0.36 * shin, r.height * w / r.width * 1.35);
    } else {
      final s = math.min(0.5 * shin / r.width, 0.42 * shin / r.height);
      w = r.width * s;
      h = r.height * s;
    }
    // the sole on the floor; a side view sits with its toe outward
    final out0 = k == 0 ? -1.0 : 1.0;
    final cx = (k == 0 ? x0 : x1) + (side ? out0 * 0.1 * w : 0);
    final bottom = ground;
    out.add(Placement(r, Rect.fromLTWH(cx - w / 2, bottom - h, w, h), mirror: flip));
  }
  return out;
}

/// A bag hanging from the hand that is further from the body (the photo's right one when even).
Placement? bagPlacement(GarmentMask m, List<V2> body) {
  final parts = _parts(m);
  if (parts.isEmpty) return null;
  // the whole bag (handles and strap are thin parts of it)
  var r = parts.first.$1;
  for (final p in parts.skip(1)) {
    r = r.expandToInclude(p.$1);
  }
  final f = BodyFrame(body);
  final mid = (f.ms.x + f.mh.x) / 2;
  final right = (body[jLW].x - mid).abs() >= (body[jRW].x - mid).abs();
  final wrist = right ? body[jLW] : body[jRW], elbow = right ? body[jLE] : body[jRE];
  // a medium bag: about half the torso tall, never wider than the shoulders
  final s = math.min(0.5 * f.torso / r.height, 0.9 * f.shW / r.width);
  final w = r.width * s, h = r.height * s;
  final down = (wrist - elbow).unit;
  final hand = wrist + down * (0.12 * f.torso);
  final outward = right ? 1.0 : -1.0;
  return Placement(r, Rect.fromLTWH(hand.x - w / 2 + outward * 0.15 * w, hand.y - 0.1 * h, w, h));
}

/// A belt round the waist: as wide as the waist (a little wider than the hips), along the hip
/// line, a little above the hip joints.
Placement? beltPlacement(GarmentMask m, List<V2> body) {
  final parts = _parts(m);
  if (parts.isEmpty) return null;
  var r = parts.first.$1;
  for (final p in parts.skip(1)) {
    r = r.expandToInclude(p.$1);
  }
  final f = BodyFrame(body);
  final hips = (body[jLH] + body[jRH]) / 2;
  final waist = f.waistW * 0.95;
  final at = hips - f.dn * (0.1 * f.torso);
  final angle = math.atan2(body[jLH].y - body[jRH].y, body[jLH].x - body[jRH].x);
  // a belt laid out straight (across or upright) is long and thin; a coiled one is shown as it is
  final across = r.width / r.height > 4, upright = r.height / r.width > 4;
  if (across || upright) {
    final len = across ? r.width : r.height, thin = across ? r.height : r.width;
    final thick = math.min(thin * waist / len, 0.1 * f.torso); // never thicker than a tenth of the torso
    // an upright belt is drawn into an upright box and turned a quarter
    return across
        ? Placement(
            r,
            Rect.fromCenter(center: Offset(at.x, at.y), width: waist, height: thick),
            angle: angle,
          )
        : Placement(
            r,
            Rect.fromCenter(center: Offset(at.x, at.y), width: thick, height: waist),
            angle: angle + math.pi / 2,
          );
  }
  final s = math.min(0.45 * f.shW / r.width, 0.2 * f.torso / r.height);
  return Placement(r, Rect.fromCenter(center: Offset(at.x, at.y), width: r.width * s, height: r.height * s));
}

/// A hat on the head ([head]: nose, left ear, right ear, left eye, right eye): as wide as the head
/// (its brim a little wider), sitting on the forehead, tilted with the eyes.
Placement? hatPlacement(GarmentMask m, List<V2> body, List<V2> head) {
  if (head.length < 5) return null;
  final parts = _parts(m);
  if (parts.isEmpty) return null;
  var r = parts.first.$1;
  for (final p in parts.skip(1)) {
    r = r.expandToInclude(p.$1);
  }
  final f = BodyFrame(body);
  final nose = head[0], earL = head[1], earR = head[2], eyeL = head[3], eyeR = head[4];
  // a head turned away shows its ears close together: never narrower than this
  final headW = math.max((earL - earR).len * 1.25, 0.38 * f.shW);
  // the middle of the skull is between the ears (the nose turns with the face, the skull less)
  final cx = 0.8 * (earL.x + earR.x) / 2 + 0.2 * nose.x;
  final eyeY = (eyeL.y + eyeR.y) / 2;
  final brim = r.width / r.height > 1.2;
  final w = headW * (brim ? 1.55 : 1.2), h = r.height * w / r.width;
  var tilt = math.atan2(eyeL.y - eyeR.y, eyeL.x - eyeR.x);
  if (tilt.abs() >= 0.5) tilt = 0; // (eyes found that far off level are not trusted)
  // the brim at the hairline, above the eyebrows: up from the eyes along the tilted head, so a
  // tilted hat stays on the head (it is turned about its own middle)
  final k = 0.3 * headW + h / 2;
  final c = Offset(cx + k * math.sin(tilt), eyeY - k * math.cos(tilt));
  return Placement(
    r,
    Rect.fromCenter(center: c, width: w, height: h),
    angle: tilt,
  );
}

/// A scarf from the neck: a long one (laid out straight) hangs down the front a little to one side;
/// a folded or square one sits at the neck.
Placement? scarfPlacement(GarmentMask m, List<V2> body) {
  final parts = _parts(m);
  if (parts.isEmpty) return null;
  var r = parts.first.$1;
  for (final p in parts.skip(1)) {
    r = r.expandToInclude(p.$1);
  }
  final f = BodyFrame(body);
  final neck = f.ms - f.dn * (0.04 * f.torso);
  final long = math.max(r.width, r.height) / math.min(r.width, r.height) > 2.2;
  if (!long) {
    final w = 0.6 * f.shW, h = r.height * w / r.width;
    return Placement(r, Rect.fromLTWH(neck.x - w / 2, neck.y - 0.05 * f.torso, w, h));
  }
  // length down the front, its width from its own shape (never thinner or wider than a scarf)
  final length = 0.85 * f.torso;
  final ratio = math.max(r.width, r.height) / math.min(r.width, r.height);
  final thick = (length / ratio).clamp(0.16 * f.shW, 0.38 * f.shW);
  final c = neck + f.dn * (length / 2 - 0.04 * f.torso) + f.across * (0.12 * f.shW);
  final lean = math.atan2(f.dn.x, f.dn.y); // the body's lean, so it hangs along the torso
  if (r.width > r.height) {
    // laid out across: turned to hang down
    return Placement(
      r,
      Rect.fromCenter(center: Offset(c.x, c.y), width: length, height: thick),
      angle: math.pi / 2 - lean,
    );
  }
  return Placement(
    r,
    Rect.fromCenter(center: Offset(c.x, c.y), width: thick, height: length),
    angle: -lean,
  );
}

/// The jewellery in a cutout: a necklace (its box) and earrings (one box per ear, or one box used
/// for both). [form]: what the piece is said to be ('necklace' or 'earrings'); else it is read
/// from the shape: a necklace with two matching earrings beside it is a set; two matching parts
/// side by side are a pair of earrings; one piece open at the top (a U or a V) or lying as a ring
/// is a necklace, and one hanging from its top an earring.
({Rect? necklace, List<Rect> earrings}) _jewelShape(GarmentMask m, String? form) {
  final parts = _parts(m);
  if (parts.isEmpty) return (necklace: null, earrings: const []);
  bool pair((Rect, int) p, (Rect, int) q) {
    final a = p.$1, b = q.$1;
    final big = math.max(p.$2, q.$2), small = math.min(p.$2, q.$2);
    final sameSize = small >= 0.5 * big && a.height / b.height < 1.6 && b.height / a.height < 1.6;
    // side by side: they overlap in height more than they do across
    final overlapY = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
    final overlapX = math.min(a.right, b.right) - math.max(a.left, b.left);
    return sameSize && overlapY > 0.5 * math.min(a.height, b.height) && overlapX < 0.2 * math.min(a.width, b.width);
  }

  List<Rect> byX(Rect a, Rect b) => [a, b]..sort((p, q) => p.center.dx.compareTo(q.center.dx));
  if (parts.length >= 3 && pair(parts[1], parts[2]) && parts[0].$2 >= 1.5 * parts[1].$2) {
    final ears = byX(parts[1].$1, parts[2].$1);
    return switch (form) {
      'necklace' => (necklace: parts[0].$1, earrings: const []),
      'earrings' => (necklace: null, earrings: ears),
      _ => (necklace: parts[0].$1, earrings: ears),
    };
  }
  if (parts.length >= 2 && form != 'necklace' && pair(parts[0], parts[1])) return (necklace: null, earrings: byX(parts[0].$1, parts[1].$1));
  var all = parts.first.$1;
  for (final p in parts.skip(1)) {
    all = all.expandToInclude(p.$1);
  }
  final necklace = switch (form) {
    'necklace' => true,
    'earrings' => false,
    _ => _openTop(m, all) || _closedRing(m, all),
  };
  return necklace ? (necklace: all, earrings: const []) : (necklace: null, earrings: [all]);
}

/// Is the piece in [r] open at the top, as a necklace laid out in a U or a V is (nothing at the
/// top in the middle, something at both sides)? An earring hangs from its top, in the middle.
bool _openTop(GarmentMask m, Rect r) {
  final y0 = r.top.round(), y1 = math.min(m.h, (r.top + 0.3 * r.height).round() + 1);
  int fill(double a, double b) {
    final x0 = (r.left + a * r.width).round().clamp(0, m.w - 1), x1 = (r.left + b * r.width).round().clamp(0, m.w - 1);
    var n = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x <= x1; x++) {
        if (m.a[y * m.w + x] != 0) n++;
      }
    }
    return n;
  }

  final midArea = math.max(1.0, (0.2 * r.width + 1) * (y1 - y0));
  return fill(0.4, 0.6) <= 0.02 * midArea && fill(0, 0.3) > 0 && fill(0.7, 1) > 0;
}

/// Does the necklace in [r] lie as a closed ring (the photo shows its back, which a front view
/// hides behind the neck)? Looks down the middle: something at the top, a gap, then more.
bool _closedRing(GarmentMask m, Rect r) {
  final x0 = (r.left + 0.4 * r.width).round().clamp(0, m.w - 1), x1 = (r.left + 0.6 * r.width).round().clamp(0, m.w - 1);
  final top = r.top.round(), mid = (r.top + 0.35 * r.height).round();
  var atTop = false, gap = false;
  for (var y = top; y < mid && y < m.h; y++) {
    var any = false;
    for (var x = x0; x <= x1; x++) {
      if (m.a[y * m.w + x] != 0) {
        any = true;
        break;
      }
    }
    if (any && !atTop) atTop = true;
    if (!any && atTop) gap = true;
  }
  return atTop && gap;
}

/// Jewellery: earrings (a pair, or one used for both) hang from the ear lobes, when the head is
/// known; a necklace hangs from the sides of the neck onto the chest, turned with the shoulders.
/// A necklace photographed as a closed ring loses its top (behind the neck). [form]: the piece's
/// kind when it says ('necklace', 'earrings'); see [_jewelShape].
List<Placement> jewelPlacements(GarmentMask m, List<V2> body, List<V2>? head, {String? form}) {
  final shape = _jewelShape(m, form);
  final f = BodyFrame(body);
  final out = <Placement>[];
  final neck = shape.necklace;
  if (neck != null) {
    var r = neck;
    if (_closedRing(m, r)) r = Rect.fromLTRB(r.left, r.top + 0.3 * r.height, r.right, r.bottom);
    // its open top at the sides of the neck, a little above the shoulder line
    final w = 0.42 * f.shW;
    final h = math.min(r.height * w / r.width, 0.6 * f.torso);
    var tilt = math.atan2(body[jLS].y - body[jRS].y, body[jLS].x - body[jRS].x);
    if (tilt.abs() >= 0.5) tilt = 0; // (shoulders found that far off level are not trusted)
    final top = f.ms - f.dn * (0.07 * f.torso);
    final c = Offset(top.x - math.sin(tilt) * h / 2, top.y + math.cos(tilt) * h / 2);
    out.add(Placement(r, Rect.fromCenter(center: c, width: w, height: h), angle: tilt));
  }
  if (shape.earrings.isEmpty || head == null || head.length < 5) return out;
  final earL = head[1], earR = head[2], eyeL = head[3], eyeR = head[4];
  final headW = math.max((earL - earR).len * 1.25, 0.38 * f.shW);
  var tilt = math.atan2(eyeL.y - eyeR.y, eyeL.x - eyeR.x);
  if (tilt.abs() >= 0.5) tilt = 0;
  final ears = [earL, earR]..sort((a, b) => a.x.compareTo(b.x));
  // a head turned to one side hides the ear on that side (the nose is out near it): no earring
  // there. Facing the camera the nose is half-way between the ears.
  final across = ears[1].x - ears[0].x;
  final t = across < 1 ? 0.5 : (head[0].x - ears[0].x) / across;
  final one = shape.earrings.length == 1;
  for (var k = 0; k < 2; k++) {
    if (k == 0 ? t < 0.2 : t > 0.8) continue;
    final r = one ? shape.earrings[0] : shape.earrings[k];
    // a drop earring about a third of the head's width long; a stud or hoop smaller
    final drop = r.height / r.width > 1.25;
    var h = drop ? 0.36 * headW : 0.16 * headW * r.height / r.width;
    var w = r.width * h / r.height;
    if (w > 0.24 * headW) {
      w = 0.24 * headW;
      h = r.height * w / r.width;
    }
    // the lobe: below the ear's middle, at about the height of the tip of the nose (measured
    // along the tilted head, so a head bent forward hangs it lower), and a little in from the
    // ear when the face is turned to the camera; the earring hangs from it
    final down = V2(-math.sin(tilt), math.cos(tilt)), side = V2(math.cos(tilt), math.sin(tilt));
    final drop2 = ((head[0] - ears[k]).dot(down) + 0.05 * headW).clamp(0.1 * headW, 0.3 * headW);
    final facing = (1 - (t - 0.5).abs() / 0.3).clamp(0.0, 1.0);
    final lobe = ears[k] + down * drop2 + side * ((k == 0 ? 1.0 : -1.0) * 0.04 * headW * facing);
    // one earring used for both ears: mirrored on the other side
    out.add(Placement(r, Rect.fromCenter(center: Offset(lobe.x, lobe.y + h / 2), width: w, height: h), mirror: one && k == 1));
  }
  return out;
}

/// What is worn round a wrist or an ankle: a watch on the person's left wrist, its face out and
/// its strap going round; a bracelet or bangle on the right wrist (a pair, or a set side by side,
/// one on each), seen edge-on as a band across the wrist: a ring photographed flat is squashed
/// into the ellipse it makes round the wrist, a bracelet laid out straight goes across it; an
/// anklet likewise at the ankles (one on the left). [form]: 'watch', 'bracelet' or 'anklet'.
///
/// [shows]: whether the person's left and right hands (ankles, for an anklet) can be seen in
/// the photo (see [handShows], [ankleShows]); one that is hidden (arms crossed, a hand in a
/// pocket, trousers to the floor) gets nothing. [covered]: whether the new clothes cover a wrist
/// or ankle (its joint, and the point on it): a long sleeve, trousers to the floor. Nothing goes
/// there either.
List<Placement> wristPlacements(
  GarmentMask m,
  List<V2> body, {
  String? form,
  ({bool left, bool right}) shows = (left: true, right: true),
  LimbFit? fit,
  bool Function(Offset at, int joint)? covered,
}) {
  final parts = _parts(m);
  if (parts.isEmpty) return const [];
  // a band across a limb at [c] (from the joints), as wide as the limb there: where the skin
  // across it shows, on that skin (the joints can be a little off the limb)
  ({Offset c, double width, double angle}) band(V2 c, V2 dir, double guess) {
    final found = fit?.call(c, V2(-dir.y, dir.x), guess);
    final at = found?.c ?? c, width = found?.width ?? guess;
    return (c: Offset(at.x, at.y), width: width, angle: math.atan2(dir.y, dir.x) - math.pi / 2);
  }

  // just above the wrist joint
  ({Offset c, double width, double angle})? at(int el, int wr) {
    final e = body[el], wv = body[wr];
    final fore = (wv - e).len;
    if (fore < 4) return null;
    final dir = (wv - e).unit;
    return band(wv - dir * (0.06 * fore), dir, 0.21 * fore);
  }

  // an anklet just above the ankle bone
  ({Offset c, double width, double angle})? atAnkle(int kn, int an) {
    final k = body[kn], a = body[an];
    final shin = (a - k).len;
    if (shin < 4) return null;
    final dir = (a - k).unit;
    return band(a - dir * (0.1 * shin), dir, 0.17 * shin);
  }

  var all = parts.first.$1;
  for (final p in parts.skip(1)) {
    all = all.expandToInclude(p.$1);
  }
  if (form == 'watch') {
    final band = shows.left ? at(jLE, jLW) : null;
    if (band == null || (covered?.call(band.c, jLW) ?? false)) return const [];
    final len = 1.1 * band.width;
    // just the face (or the strap closed round it): all of it, about as wide as the wrist
    final aspect = all.height / all.width;
    if (aspect > 0.6 && aspect < 1.6) {
      final w = 0.95 * band.width;
      return [Placement(all, Rect.fromCenter(center: band.c, width: w, height: w * aspect), angle: band.angle)];
    }
    // the face and the start of the strap: the middle half along the strap
    final upright = aspect >= 1;
    if (upright) {
      final src = Rect.fromLTRB(all.left, all.center.dy - 0.25 * all.height, all.right, all.center.dy + 0.25 * all.height);
      final thick = math.min(len * src.width / src.height, 1.0 * band.width);
      // drawn upright, then turned a quarter so the strap goes round the wrist
      return [Placement(src, Rect.fromCenter(center: band.c, width: thick, height: len), angle: band.angle + math.pi / 2)];
    }
    final src = Rect.fromLTRB(all.center.dx - 0.25 * all.width, all.top, all.center.dx + 0.25 * all.width, all.bottom);
    final thick = math.min(len * src.height / src.width, 1.0 * band.width);
    return [Placement(src, Rect.fromCenter(center: band.c, width: len, height: thick), angle: band.angle)];
  }
  // bracelets: a pair or a set side by side goes on both wrists, one on the right wrist (the
  // left when only that hand shows); anklets the same at the ankles, one on the left ankle
  final two = parts.length >= 2 && parts[1].$2 >= 0.5 * parts[0].$2;
  final pieces = two ? ([parts[0].$1, parts[1].$1]..sort((a, b) => a.center.dx.compareTo(b.center.dx))) : [all];
  final ankle = form == 'anklet';
  final r0 = ankle ? (jRK, jRA) : (jRE, jRW), l0 = ankle ? (jLK, jLA) : (jLE, jLW);
  final limbs = two
      ? [if (shows.right) (r0.$1, r0.$2, 0), if (shows.left) (l0.$1, l0.$2, 1)]
      : ankle
      ? [if (shows.left) (l0.$1, l0.$2, 0) else if (shows.right) (r0.$1, r0.$2, 0)]
      : [if (shows.right) (r0.$1, r0.$2, 0) else if (shows.left) (l0.$1, l0.$2, 0)];
  final out = <Placement>[];
  for (final (j0, j1, k) in limbs) {
    final band = ankle ? atAnkle(j0, j1) : at(j0, j1);
    if (band != null && !(covered?.call(band.c, j1) ?? false)) _round(m, pieces[k], band, out);
  }
  return out;
}

/// A bracelet or anklet ([r] of [m]) round a limb at [band]: laid out straight it goes across;
/// a ring (a bangle, a stack of them) shows its front, a band across the limb.
void _round(GarmentMask m, Rect r, ({Offset c, double width, double angle}) band, List<Placement> out) {
  final aspect = r.width / r.height;
  if (aspect > 3 || aspect < 1 / 3) {
    // as thick as its own shape says
    final long = math.max(r.width, r.height), thin = math.min(r.width, r.height);
    final w = 1.15 * band.width, h = math.min(w * thin / long, 0.3 * band.width);
    out.add(
      aspect > 3
          ? Placement(r, Rect.fromCenter(center: band.c, width: w, height: h), angle: band.angle)
          : Placement(r, Rect.fromCenter(center: band.c, width: h, height: w), angle: band.angle + math.pi / 2),
    );
    return;
  }
  // a ring: its front is seen face on, a band across the limb, curving away at the ends. That is
  // the bottom of the ring in the photo (its middle, where it runs nearly level: as far out as it
  // stays within twice its thickness of the bottom), as deep on the limb as the ring is thick for
  // its size, never under two pixels (a small person's anklet, a wire bangle still show). An open
  // ring (a cuff, a kada) with its gap at the bottom shows its top, turned over.
  final d = r.width, rad = d / 2;
  // (the bottom, unless there is a gap there or the top is much the heavier: a ring's stone)
  final heavyTop = _gapAt(m, r, bottom: false) == false && _edgeThickness(m, r, bottom: false) > 1.5 * _edgeThickness(m, r, bottom: true);
  final atBottom = _gapAt(m, r, bottom: true) == false && !heavyTop;
  final t = math.max(1.0, _edgeThickness(m, r, bottom: atBottom));
  final half = math.min(0.3 * d, math.sqrt(2 * rad * t));
  final strip = atBottom
      ? Rect.fromLTRB(r.center.dx - half, math.max(r.top, r.bottom - 2 * t), r.center.dx + half, r.bottom)
      : Rect.fromLTRB(r.center.dx - half, r.top, r.center.dx + half, math.min(r.bottom, r.top + 2 * t));
  final depth = math.max(2.0, 1.25 * band.width * t / d);
  final h = math.min(strip.height * depth / t, 0.5 * band.width);
  out.add(
    Placement(
      strip,
      Rect.fromCenter(center: band.c, width: 1.15 * band.width, height: h),
      // (turned over: half a turn and flipped left to right)
      angle: atBottom ? band.angle : band.angle + math.pi,
      mirror: !atBottom,
    ),
  );
}

/// Is there a gap in the ring in [r] at its bottom (or top), in the middle (an open cuff)? Null
/// when there is no ring there at all.
bool? _gapAt(GarmentMask m, Rect r, {required bool bottom}) {
  final x = r.center.dx.round().clamp(0, m.w - 1);
  final reach = (0.15 * r.height).round().clamp(1, m.h);
  for (var k = 0; k < reach; k++) {
    final y = bottom ? r.bottom.round() - 1 - k : r.top.round() + k;
    if (y < 0 || y >= m.h) continue;
    if (m.a[y * m.w + x] != 0) return false;
  }
  return true;
}

/// How thick the ring in [r] is at the bottom (or top), in the middle (pixels of [m]).
double _edgeThickness(GarmentMask m, Rect r, {required bool bottom}) {
  final x = r.center.dx.round().clamp(0, m.w - 1);
  var y = bottom ? math.min(m.h - 1, r.bottom.round() - 1) : math.max(0, r.top.round());
  final step = bottom ? -1 : 1;
  bool inside(int y) => y >= 0 && y < m.h && y >= r.top && y < r.bottom;
  while (inside(y) && m.a[y * m.w + x] == 0) {
    y += step;
  }
  var n = 0;
  while (inside(y) && m.a[y * m.w + x] != 0) {
    n++;
    y += step;
  }
  return n.toDouble();
}

/// Can the person's hand at the end of this forearm be seen in the photo ([rgba]: its pixels)?
/// Some of the person's own skin just beyond the wrist; none when the arms are crossed or a hand
/// is in a pocket. With [head] (nose, ears, eyes) the skin is the colour of their face (a beige
/// coat is skin-coloured to a general rule, but not to the face); without it, the general rule.
bool handShows(Uint8List rgba, int w, int h, List<V2> body, int el, int wr, [List<V2>? head]) {
  final e = body[el], wv = body[wr];
  final fore = (wv - e).len;
  if (fore < 4) return false;
  // the hand, or the bare wrist itself (a hand held out flat is thin)
  return _skinShows(rgba, w, h, wv + (wv - e) * 0.3, 0.14 * fore, head) || _skinShows(rgba, w, h, wv - (wv - e) * 0.06, 0.1 * fore, head);
}

/// Is the person's leg bare just above this ankle (no trousers down to the shoe)? See [handShows].
bool ankleShows(Uint8List rgba, int w, int h, List<V2> body, int kn, int an, [List<V2>? head]) {
  final k = body[kn], a = body[an];
  final shin = (a - k).len;
  if (shin < 4) return false;
  return _skinShows(rgba, w, h, a - (a - k) * 0.15, 0.07 * shin, head);
}

bool _skinShows(Uint8List rgba, int w, int h, V2 at, double radius, List<V2>? head) {
  final skin = skinTest(rgba, w, h, head);
  var n = 0, found = 0;
  _disc(w, h, at, radius, (i) {
    n++;
    if (skin(i)) found++;
  });
  return n > 0 && found >= 0.25 * n;
}

/// Where a limb is across a line (see [limbFit]): its middle and width, or null.
typedef LimbFit = ({V2 c, double width})? Function(V2 c, V2 across, double guess);

/// Finds a limb across the photo: from [c] along [across] (a unit vector) the run of the
/// person's skin through or nearest to [c], when it is about as wide as [guess] (0.3 to 1.6
/// times, after a little is added for its shaded side); else null (a sleeve over it, or something
/// else there).
LimbFit limbFit(Uint8List rgba, int w, int h, List<V2>? head) {
  final skin = skinTest(rgba, w, h, head);
  return (c, across, guess) {
    final reach = 1.6 * guess, step = 0.5;
    final n = (2 * reach / step).floor() + 1;
    final on = List<bool>.generate(n, (k) {
      final p = c + across * (-reach + k * step);
      final x = p.x.floor(), y = p.y.floor();
      return x >= 0 && y >= 0 && x < w && y < h && skin((y * w + x) * 4);
    });
    // runs of skin, bridging gaps of a pixel or so
    final runs = <(int, int)>[];
    var start = -1, gap = 0;
    for (var k = 0; k <= n; k++) {
      final v = k < n && on[k];
      if (v) {
        if (start < 0) start = k;
        gap = 0;
      } else if (start >= 0 && (++gap > 3 || k == n)) {
        runs.add((start, k - gap));
        start = -1;
        gap = 0;
      }
    }
    final mid = (n - 1) / 2;
    (int, int)? best;
    var bestD = double.infinity;
    for (final r in runs) {
      final d = mid < r.$1 ? r.$1 - mid : (mid > r.$2 ? mid - r.$2 : 0.0);
      if (d < bestD) {
        bestD = d;
        best = r;
      }
    }
    if (best == null || bestD * step > 0.5 * guess) return null;
    // a run reaching the end of where it looked runs on into something else (a bare thigh
    // beside the wrist): not this limb
    if (best.$1 == 0 || best.$2 >= n - 1) return null;
    // (the shaded side of a limb is darker and greyer than the face: a little more than the
    // skin found is limb)
    final width = 1.15 * (best.$2 - best.$1 + 1) * step;
    if (width < 0.3 * guess || width > 1.6 * guess) return null;
    return (c: c + across * (-reach + (best.$1 + best.$2) / 2 * step), width: width);
  };
}

/// Is the pixel at an RGBA offset the person's skin? With [head] (nose, ears, eyes): the hue of
/// their face (a beige coat or sand is skin-coloured to a general rule, but not to the face);
/// without it, the general rule.
bool Function(int i) skinTest(Uint8List rgba, int w, int h, List<V2>? head) {
  List<double>? face;
  if (head != null && head.length >= 5) {
    final c = (head[0] + (head[3] + head[4]) / 2) / 2, r = 0.25 * (head[1] - head[2]).len;
    final ls = <double>[], as = <double>[], bs = <double>[];
    _disc(w, h, c, r, (i) {
      final lab = rgbToLab(rgba[i], rgba[i + 1], rgba[i + 2]);
      ls.add(lab[0]);
      as.add(lab[1]);
      bs.add(lab[2]);
    });
    double median(List<double> v) => (v..sort())[v.length ~/ 2];
    if (ls.length >= 9) face = [median(ls), median(as), median(bs)];
  }
  final ref = face;
  if (ref == null) return (i) => isSkin(rgba[i], rgba[i + 1], rgba[i + 2]);
  // the same hue as the face; lighter or darker as the light falls (a sunlit ankle, a face in
  // shade), but not by everything (sand, a beige coat are of another hue or lightness)
  return (i) {
    final lab = rgbToLab(rgba[i], rgba[i + 1], rgba[i + 2]);
    final da = lab[1] - ref[1], db = lab[2] - ref[2];
    return da * da + db * db < 9 * 9 && (lab[0] - ref[0]).abs() < 30;
  };
}

/// Calls [f] with the RGBA offset of each pixel of a w x h picture inside the circle.
void _disc(int w, int h, V2 c, double r, void Function(int i) f) {
  for (var y = math.max(0, (c.y - r).floor()); y <= math.min(h - 1, (c.y + r).ceil()); y++) {
    for (var x = math.max(0, (c.x - r).floor()); x <= math.min(w - 1, (c.x + r).ceil()); x++) {
      if ((V2(x + 0.5, y + 0.5) - c).len <= r) f((y * w + x) * 4);
    }
  }
}


/// A ring on the ring finger of the person's left hand (the right when the left cannot be told):
/// a band across the finger, a little beyond the knuckles, as wide as a finger; its heavier side
/// (the stone) showing. [hands]: the left pinky, index and thumb, then the right ones (see
/// BodyPose.hands); without them nothing is placed.
List<Placement> ringPlacements(GarmentMask m, List<V2> body, List<V2>? hands) {
  if (hands == null || hands.length < 6) return const [];
  final parts = _parts(m);
  if (parts.isEmpty) return const [];
  var all = parts.first.$1;
  for (final p in parts.skip(1)) {
    all = all.expandToInclude(p.$1);
  }
  for (final (wr, pinky, index) in [(jLW, hands[0], hands[1]), (jRW, hands[3], hands[4])]) {
    final w = body[wr];
    final span = (index - pinky).len, knuckles = (index + pinky) / 2;
    final palm = (knuckles - w).len;
    if (palm < 3) continue; // (this hand's points are not to be trusted)
    final dir = (knuckles - w).unit;
    // index, middle, ring, little finger: the ring finger two thirds of the way to the little one
    final knuckle = index + (pinky - index) * 0.67;
    final at = knuckle + dir * (0.35 * palm);
    final finger = math.max(2.0, math.max(0.22 * span, 0.18 * palm));
    final out = <Placement>[];
    _round(m, all, (c: Offset(at.x, at.y), width: finger, angle: math.atan2(dir.y, dir.x) - math.pi / 2), out);
    return out;
  }
  return const [];
}
