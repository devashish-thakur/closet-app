// Where shoes and a bag go on a person in a try-on photo. They are not bent to the body like
// clothes: each is placed whole, at the feet or hanging from a hand, at a size taken from the body.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import '../engine/imageops.dart' show components;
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
        ? Placement(r, Rect.fromCenter(center: Offset(at.x, at.y), width: waist, height: thick), angle: angle)
        : Placement(r, Rect.fromCenter(center: Offset(at.x, at.y), width: thick, height: waist), angle: angle + math.pi / 2);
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
  return Placement(r, Rect.fromCenter(center: c, width: w, height: h), angle: tilt);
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
    return Placement(r, Rect.fromCenter(center: Offset(c.x, c.y), width: length, height: thick), angle: math.pi / 2 - lean);
  }
  return Placement(r, Rect.fromCenter(center: Offset(c.x, c.y), width: thick, height: length), angle: -lean);
}