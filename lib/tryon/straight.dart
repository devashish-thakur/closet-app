// Only garments photographed straight can be tried on: they are fitted to one pose (the person
// standing straight, facing the camera), and a garment seen at an angle, folded, or on someone
// turned, bent or sitting does not map onto it. This tells which photos are straight, and why
// not when they are not.
import 'dart:math' as math;

import '../engine/imageops.dart' show keepMajor;
import '../models.dart' show Category;
import 'compose.dart' show isClothesKind, kindBottom, kindTop;
import 'fit.dart';

/// Why a garment's photo is not straight enough to try on, in words for the person; null when it
/// is. [wearer]: the joints of whoever wore it in the photo (cutout pixels), when it was cut from
/// a worn photo; else it was laid flat or shot on its own. Only clothes are checked: shoes, bags
/// and jewellery are placed whole, not fitted.
/// [full]: a dress or jumpsuit (worn on the legs too). [style]: a top's style (a strapless one
/// is not taken for folded).
String? straightIssue(GarmentMask m, int kind, List<V2>? wearer, {bool full = false, String? style}) {
  if (!isClothesKind(kind)) return null;
  final issues = straightIssues(m, wearer);
  if (full) return issues['full'];
  if (kind == kindBottom) return issues['bottom'];
  return _topIssue(issues, kind == kindTop ? style : null);
}

/// A top that is a plain band round the chest, nothing over the shoulders: laid flat it is the
/// same block as a folded top, so its style tells them apart.
bool isStrapless(String? style) => style != null && RegExp('tube|strapless|bandeau').hasMatch(style.toLowerCase());

String? _topIssue(Map<String, String> issues, String? style) => issues['top'] ?? (isStrapless(style) ? null : issues['folded']);

/// [straightIssue] for each way the garment could be worn ('top' for a top or outer layer,
/// 'bottom', 'full' for a dress; 'folded' for a top that looks folded, which a strapless one
/// also does): only those that are not straight are in it. Worked out once, when it is cut out,
/// so the verdict follows whatever category (and style) the person then gives it.
Map<String, String> straightIssues(GarmentMask m, List<V2>? wearer) {
  final out = <String, String>{};
  if (wearer != null && wearer.length == jointCount) {
    for (final as in const ['top', 'bottom', 'full']) {
      if (_wornIssue(wearer, as) case final why?) out[as] = why;
    }
    return out;
  }
  final same = flatSymmetry(m);
  if (same != null && same < flatSymmetryNeeded) {
    const why = 'it is not photographed straight (folded, at an angle, or not laid out flat)';
    return {'top': why, 'bottom': why, 'full': why};
  }
  // the same on both sides, but on its side or upside down (trousers laid across a bed)
  if (_bottomTurned(m) case final why?) out['bottom'] = why;
  // the same on both sides, but folded: a top is fitted by its sleeves (or armholes) and shoulders
  if (looksFolded(m)) out['folded'] = 'it looks folded, or its sleeves are tucked in or lie against its sides (lay it out with the sleeves out; a strapless top: set its style to tube top)';
  return out;
}

/// A top folded (as shops stack them) or with its sleeves tucked behind, or lying against its
/// sides right down to its hem: a plain block, its sides straight from the shoulders down. (On a
/// hanger with the sleeves ending above the hem, the body shows below them: that is fitted.) A top laid out
/// flat or on a hanger shows its sleeves past its body, or its armholes cutting into it at the
/// top; then it can be fitted. (A strapless tube top looks the same and is taken for folded:
/// photographed worn, it is fine.) Real product photos of tops fill at most 0.84 of their box
/// below the collar; folded, 0.9 or more. Not used for trousers or dresses: a pencil skirt or a
/// sheath dress is such a block. Only the garment's main part is looked at (a stray speck of
/// background left in the cutout does not change its box).
bool looksFolded(GarmentMask whole) {
  final m = GarmentMask(whole.w, whole.h, keepMajor(whole.a, whole.w, whole.h, 1));
  final rows = m.rowRange;
  if (rows == null) return false;
  final (y0, y1) = rows;
  final hh = (y1 - y0).toDouble();
  if (hh < 20) return false;
  // each row's width, from its first to its last garment pixel
  final first = List<int>.filled(m.h, -1), last = List<int>.filled(m.h, -1);
  final from = (y0 + 0.1 * hh).ceil(); // (below the collar)
  var below = 0;
  for (var y = y0; y <= y1; y++) {
    for (var x = 0; x < m.w; x++) {
      if (m.a[y * m.w + x] == 0) continue;
      if (first[y] < 0) first[y] = x;
      last[y] = x;
      if (y >= from) below++;
    }
  }
  int width(int y) => first[y] < 0 ? 0 : last[y] - first[y] + 1;
  // the body's width, low down (where no sleeve or armhole reaches)
  final low = [for (var y = (y0 + 0.55 * hh).round(); y <= (y0 + 0.9 * hh).round(); y++) width(y)]..sort();
  final body = low[low.length ~/ 2];
  if (body < 10) return false;
  // straight sides from the shoulders down: no sleeve sticks out past the body (even a cap
  // sleeve) and no armhole cuts into it
  var out = 0, cut = 0, n = 0;
  for (var y = y0; y <= (y0 + 0.45 * hh).round(); y++) {
    final wy = width(y);
    if (wy > 1.05 * body) out++;
    if (y >= y0 + 0.12 * hh) {
      n++;
      if (wy < 0.95 * body) cut++;
    }
  }
  if (out > 0.05 * (0.45 * hh) || cut > 0.15 * n) return false;
  // sleeves hanging against its sides (on a hanger) that end above its hem: below their cuffs it
  // is the body alone, much narrower; then the sleeves can be told apart and it is not folded
  final r75 = (y0 + 0.75 * hh).round();
  final cx = first[r75] < 0 ? m.w / 2 : (first[r75] + last[r75]) / 2;
  if (sleevesAlongBody(m, y0, y1, cx) != null) return false;
  // below the collar it fills its box: no gaps between sleeves and body
  var x0 = m.w, x1 = -1;
  for (var y = from; y <= y1; y++) {
    if (first[y] < 0) continue;
    if (first[y] < x0) x0 = first[y];
    if (last[y] > x1) x1 = last[y];
  }
  if (x1 < x0) return false;
  return below / ((y1 - from + 1) * (x1 - x0 + 1)) >= 0.9;
}

/// Verdicts as kept by an older version: those from versions that kept a top that looks folded
/// under 'top' (it is now kept apart, as 'folded', so a strapless top is not refused for it).
Map<String, String> keptIssues(Map<String, String> m) {
  final top = m['top'];
  if (top == null || !top.startsWith('it looks folded')) return m;
  return {...m}
    ..remove('top')
    ..['folded'] = top;
}

/// The verdict for a garment of category [c] and [style] (see [straightIssues]); null when it is
/// straight, not known, or not fitted at all (shoes, accessories).
String? straightIssueFor(Map<String, String>? issues, Category c, [String? style]) => issues == null
    ? null
    : switch (c) {
        Category.top => _topIssue(issues, style),
        Category.outer => _topIssue(issues, null), // (a jacket is never strapless)
        Category.bottom => issues['bottom'],
        Category.dress => issues['full'],
        _ => null,
      };

/// Only the part of the body the garment is worn on is looked at: shop photos are often cropped
/// (trousers from the waist down), and the joints outside the picture are guesses.
String? _wornIssue(List<V2> j, String as) {
  final upper = as != 'bottom', legs = as != 'top';
  final ms = (j[jLS] + j[jRS]) / 2, mh = (j[jLH] + j[jRH]) / 2;
  if (upper) {
    final torso = (mh - ms).len;
    if (torso < 4) return null; // too little to tell
    final span = (j[jLS] - j[jRS]).len;
    if (j[jLS].x < j[jRS].x) return 'the person wearing it has their back to the camera';
    if (span < 0.42 * torso) return 'the person wearing it is turned to the side';
    if ((ms.x - mh.x).abs() > 0.15 * torso || (j[jLS].y - j[jRS].y).abs() > 0.2 * span) return 'the person wearing it is leaning or tilted';
    if (as == 'top') {
      // arms across the front hide the garment
      for (final w in [j[jLW], j[jRW], j[jLE], j[jRE]]) {
        if ((w.x - ms.x).abs() < 0.3 * span && w.y > ms.y && w.y < mh.y + 0.3 * torso) return 'the arms of the person wearing it cross in front of it';
      }
    }
  }
  if (legs) {
    final thigh = ((j[jLK] - j[jLH]).len + (j[jRK] - j[jRH]).len) / 2;
    if (thigh < 4) return null;
    if (!upper) {
      // (from the hips alone: facing the camera, the hips are a fair part of a thigh apart)
      if (j[jLH].x < j[jRH].x) return 'the person wearing it has their back to the camera';
      if ((j[jLH] - j[jRH]).len < 0.25 * thigh) return 'the person wearing it is turned to the side';
    }
    for (final (h, k, a) in const [(jLH, jLK, jLA), (jRH, jRK, jRA)]) {
      if (_bend(j[h], j[k], j[a]) > 30) return 'the person wearing it is sitting or bending a leg';
    }
    if (j[jLA].x < j[jRA].x || j[jLK].x < j[jRK].x) return 'the legs of the person wearing it are crossed';
  }
  return null;
}

/// Trousers laid on their side or upside down: upright, they split into legs at the bottom; on
/// their side the split is at one end of the columns, upside down at the top. (A skirt has no
/// split to tell by.)
String? _bottomTurned(GarmentMask m) {
  final rows = m.rowRange;
  if (rows == null) return null;
  final cols = m.columns;
  if (cols.isEmpty) return null;
  final (y0, y1) = rows;
  final x0 = cols.first, x1 = cols.last;
  int runsRow(int y) {
    var n = 0;
    var inRun = false;
    for (var x = x0; x <= x1; x++) {
      final v = m.a[y * m.w + x] != 0;
      if (v && !inRun) n++;
      inRun = v;
    }
    return n;
  }

  int runsCol(int x) {
    var n = 0;
    var inRun = false;
    for (var y = y0; y <= y1; y++) {
      final v = m.a[y * m.w + x] != 0;
      if (v && !inRun) n++;
      inRun = v;
    }
    return n;
  }

  // most common number of runs over a band of rows (or columns)
  int band(int a, int b, int Function(int) runs) {
    final c = <int, int>{};
    for (var k = a; k <= b; k++) {
      final r = runs(k);
      c[r] = (c[r] ?? 0) + 1;
    }
    return c.entries.reduce((p, q) => q.value > p.value ? q : p).key;
  }

  final h = y1 - y0, w = x1 - x0;
  if (h < 10 || w < 10) return null;
  final bottom = band(y1 - h ~/ 8, y1, runsRow), top = band(y0, y0 + h ~/ 8, runsRow);
  final left = band(x0, x0 + w ~/ 8, runsCol), right = band(x1 - w ~/ 8, x1, runsCol);
  const why = 'it is photographed on its side or upside down';
  if (bottom < 2 && (left >= 2 || right >= 2)) return why; // the legs at one side
  if (top >= 2 && bottom < 2) return why; // the legs at the top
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
