// Only garments photographed straight can be tried on: they are fitted to one pose (the person
// standing straight, facing the camera), and a garment seen at an angle, folded, or on someone
// turned, bent or sitting does not map onto it. This tells which photos are straight, and why
// not when they are not.
import 'dart:math' as math;

import 'compose.dart' show isClothesKind, isTopKind, kindBottom;
import 'fit.dart';

/// Why a garment's photo is not straight enough to try on, in words for the person; null when it
/// is. [wearer]: the joints of whoever wore it in the photo (cutout pixels), when it was cut from
/// a worn photo; else it was laid flat or shot on its own. Only clothes are checked: shoes, bags
/// and jewellery are placed whole, not fitted.
/// [full]: a dress or jumpsuit (worn on the legs too).
String? straightIssue(GarmentMask m, int kind, List<V2>? wearer, {bool full = false}) {
  if (!isClothesKind(kind)) return null;
  if (wearer != null && wearer.length == jointCount) return _wornIssue(wearer, kind, full);
  final same = flatSymmetry(m);
  if (same != null && same < flatSymmetryNeeded) return 'it is not photographed straight (folded, at an angle, or not laid out flat)';
  return null;
}

String? _wornIssue(List<V2> j, int kind, bool full) {
  final ms = (j[jLS] + j[jRS]) / 2, mh = (j[jLH] + j[jRH]) / 2;
  final torso = (mh - ms).len;
  if (torso < 4) return null; // too little to tell
  final span = (j[jLS] - j[jRS]).len;
  if (j[jLS].x < j[jRS].x) return 'the person wearing it has their back to the camera';
  if (span < 0.42 * torso) return 'the person wearing it is turned to the side';
  if ((ms.x - mh.x).abs() > 0.15 * torso || (j[jLS].y - j[jRS].y).abs() > 0.2 * span) return 'the person wearing it is leaning or tilted';
  if (isTopKind(kind)) {
    // arms across the front hide the garment
    for (final w in [j[jLW], j[jRW], j[jLE], j[jRE]]) {
      if ((w.x - ms.x).abs() < 0.3 * span && w.y > ms.y && w.y < mh.y + 0.3 * torso) return 'the arms of the person wearing it cross in front of it';
    }
  }
  if (kind == kindBottom || full) {
    for (final (h, k, a) in const [(jLH, jLK, jLA), (jRH, jRK, jRA)]) {
      if (_bend(j[h], j[k], j[a]) > 30) return 'the person wearing it is sitting or bending a leg';
    }
    if (j[jLA].x < j[jRA].x || j[jLK].x < j[jRK].x) return 'the legs of the person wearing it are crossed';
  }
  return null;
}

/// A garment laid flat or shot on its own is straight when it is upright and the same on both
/// sides, as a front view is (folded, at an angle, or hanging crooked, it is not): how much of it
/// matches its mirror image about its middle, 0..1. Null when there is too little to tell.
double? flatSymmetry(GarmentMask m) {
  final rows = m.rowRange;
  if (rows == null) return null;
  // its middle: where its mass balances left to right
  var sx = 0.0, n = 0;
  for (var y = rows.$1; y <= rows.$2; y++) {
    for (var x = 0; x < m.w; x++) {
      if (m.a[y * m.w + x] != 0) {
        sx += x;
        n++;
      }
    }
  }
  if (n < 50) return null;
  final cx = sx / n;
  // how much of it matches its mirror image about that middle
  var both = 0;
  for (var y = rows.$1; y <= rows.$2; y++) {
    for (var x = 0; x < m.w; x++) {
      if (m.a[y * m.w + x] == 0) continue;
      final mx = (2 * cx - x).round();
      if (mx >= 0 && mx < m.w && m.a[y * m.w + mx] != 0) both++;
    }
  }
  return both / n;
}

/// How much of a flat garment must match its mirror image to count as straight.
const flatSymmetryNeeded = 0.8;

/// How far a limb bends at its middle joint, in degrees.
double _bend(V2 a, V2 b, V2 c) {
  final u = b - a, v = c - b;
  final cos = (u.x * v.x + u.y * v.y) / math.max(1e-6, u.len * v.len);
  return math.acos(cos.clamp(-1.0, 1.0)) * 180 / math.pi;
}

/// What a person can do about a garment that is not straight.
const straightFix = 'Use a straight photo of it: from the front, laid flat or on a hanger, or worn by someone standing straight and facing the camera.';
