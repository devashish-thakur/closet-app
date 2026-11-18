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
