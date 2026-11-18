// Fits a garment cutout onto a body in a photo.
//
// Every garment gets a skeleton: where the wearer's joints would sit inside it. A cutout made from
// a worn photo uses the joints of the person who wore it; a flat-lay is read from its outline.
// Each part of the garment then follows one body segment (torso, upper arm, forearm, thigh, shin),
// blended at the joints, and the result is a triangle mesh the screen can draw.
//
// Pure Dart: no Flutter types, so it runs anywhere and is tested against reference numbers.
import 'dart:math' as math;
import 'dart:typed_data';

class V2 {
  final double x, y;
  const V2(this.x, this.y);
  V2 operator +(V2 o) => V2(x + o.x, y + o.y);
  V2 operator -(V2 o) => V2(x - o.x, y - o.y);
  V2 operator *(double k) => V2(x * k, y * k);
  V2 operator /(double k) => V2(x / k, y / k);
  double dot(V2 o) => x * o.x + y * o.y;
  double get len => math.sqrt(x * x + y * y);
  V2 get unit {
    final n = len;
    return n > 1e-6 ? V2(x / n, y / n) : const V2(0, 1);
  }

  V2 get perp => V2(-y, x);
  @override
  String toString() => '(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})';
}

/// The twelve joints the fit uses. "Left" is the person's own left: on the right of the picture
/// when they face the camera.
const jLS = 0, jRS = 1, jLE = 2, jRE = 3, jLW = 4, jRW = 5, jLH = 6, jRH = 7, jLK = 8, jRK = 9, jLA = 10, jRA = 11;
const jointCount = 12;

List<V2> jointsFromList(List<num> flat) => [for (var i = 0; i + 1 < flat.length; i += 2) V2(flat[i].toDouble(), flat[i + 1].toDouble())];
List<double> jointsToList(List<V2> j) => [
  for (final p in j) ...[p.x, p.y],
];

/// Where a garment is, as a mask (1 = garment).
class GarmentMask {
  final int w, h;
  final Uint8List a;
  GarmentMask(this.w, this.h, this.a);

  /// From RGBA pixels (alpha above half counts as garment).
  factory GarmentMask.fromRgba(int w, int h, Uint8List rgba) {
    final a = Uint8List(w * h);
    for (var i = 0; i < w * h; i++) {
      a[i] = rgba[i * 4 + 3] > 127 ? 1 : 0;
    }
    return GarmentMask(w, h, a);
  }

  int _row(num y) => y.toInt().clamp(0, h - 1);

  /// Columns of garment pixels on a row.
  List<int> rowXs(num y) {
    final r = _row(y) * w;
    return [
      for (var x = 0; x < w; x++)
        if (a[r + x] != 0) x,
    ];
  }

  /// What the fit reads from the garment's shape (it does not change with the body), kept so a
  /// live preview can fit it again every frame cheaply.
  final _memo = <String, Object?>{};
  T _keep<T>(String key, T Function() make) {
    if (_memo.containsKey(key)) return _memo[key] as T;
    final v = make();
    _memo[key] = v;
    return v;
  }

  /// First and last rows / columns that hold any garment.
  (int, int)? get rowRange => _keep('rows', _rowRange);
  (int, int)? _rowRange() {
    int? top, bot;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (a[y * w + x] != 0) {
          top ??= y;
          bot = y;
          break;
        }
      }
    }
    return top == null ? null : (top, bot!);
  }

  List<int> get columns => _keep('cols', _columns);
  List<int> _columns() {
    final used = Uint8List(w);
    for (var i = 0; i < a.length; i++) {
      if (a[i] != 0) used[i % w] = 1;
    }
    return [
      for (var x = 0; x < w; x++)
        if (used[x] != 0) x,
    ];
  }

  int get area => _keep('area', _area);
  int _area() {
    var n = 0;
    for (final v in a) {
      n += v;
    }
    return n;
  }
}

/// The run of garment pixels on row [y] that contains (or is nearest to) column [cx].
/// Small gaps in a cutout are not edges.
(double, double)? centreRun(GarmentMask m, num y, double cx) {
  final xs = m.rowXs(y);
  if (xs.isEmpty) return null;
  final gap = 0.04 * m.w;
  var start = xs.first;
  (double, double)? best;
  var bestD = double.infinity;
  void close(int s, int e) {
    final d = math.max(0.0, math.max(s - cx, cx - e));
    if (d < bestD) {
      bestD = d;
      best = (s.toDouble(), e.toDouble());
    }
  }

  for (var i = 1; i < xs.length; i++) {
    if (xs[i] - xs[i - 1] > gap) {
      close(start, xs[i - 1]);
      start = xs[i];
    }
  }
  close(start, xs.last);
  return best;
}

/// The two runs either side of the widest gap on row [y] (trouser legs), if the gap is real.
((double, double), (double, double))? legRuns(GarmentMask m, num y, double minGap) {
  final xs = m.rowXs(y);
  if (xs.length < 2) return null;
  var at = 0, widest = -1;
  for (var i = 0; i + 1 < xs.length; i++) {
    final d = xs[i + 1] - xs[i];
    if (d > widest) {
      widest = d;
      at = i;
    }
  }
  if (widest < minGap) return null;
  return ((xs.first.toDouble(), xs[at].toDouble()), (xs[at + 1].toDouble(), xs.last.toDouble()));
}

/// Body measures every garment uses.
class BodyFrame {
  final V2 ms, mh, across, down;
  final double shW, torso, waistW;
  BodyFrame._(this.ms, this.mh, this.across, this.down, this.shW, this.torso, this.waistW);

  factory BodyFrame(List<V2> b) {
    final ms = (b[jLS] + b[jRS]) / 2, mh = (b[jLH] + b[jRH]) / 2;
    final sh = (b[jLS] - b[jRS]).len, hip = (b[jLH] - b[jRH]).len, torso = (mh - ms).len;
    // facing the camera, shoulders are about 0.62 of the torso length; a turned body shows them
    // narrower. Take the larger reading so a slight turn does not shrink the clothes.
    final shW = math.max(sh, 0.55 * torso);
    final across = sh > 0.2 * torso ? (b[jLS] - b[jRS]).unit : const V2(1, 0);
    return BodyFrame._(ms, mh, across, (mh - ms).unit, shW, torso, math.max(1.75 * hip, 1.05 * shW));
  }

  /// The body's "down" at right angles to its shoulder line.
  V2 get dn {
    final p = across.perp;
    return p.dot(down) < 0 ? p * -1 : p;
  }
}

/// A 2x2 matrix and a shift: p -> M p + t.
class Affine {
  final double a, b, c, d, tx, ty;
  const Affine(this.a, this.b, this.c, this.d, this.tx, this.ty);
  V2 apply(V2 p) => V2(a * p.x + b * p.y + tx, c * p.x + d * p.y + ty);

  /// Along the bone p0->p1 stretches to q0->q1; across it scales by [s].
  factory Affine.limb(V2 p0, V2 p1, V2 q0, V2 q1, double s) {
    final u = (p1 - p0).unit, v = u.perp, bigU = (q1 - q0).unit, bigV = bigU.perp;
    final k = (q1 - q0).len / math.max(1e-6, (p1 - p0).len);
    final a = bigU.x * u.x * k + bigV.x * v.x * s, b = bigU.x * u.y * k + bigV.x * v.y * s;
    final c = bigU.y * u.x * k + bigV.y * v.x * s, d = bigU.y * u.y * k + bigV.y * v.y * s;
    return Affine(a, b, c, d, q0.x - (a * p0.x + b * p0.y), q0.y - (c * p0.x + d * p0.y));
  }

  /// Garment x axis -> [ax], garment y axis -> [dn], both scaled by [s]; [from] lands on [to].
  factory Affine.frame(V2 ax, V2 dn, double s, V2 from, V2 to) {
    final a = ax.x * s, b = dn.x * s, c = ax.y * s, d = dn.y * s;
    return Affine(a, b, c, d, to.x - (a * from.x + b * from.y), to.y - (c * from.x + d * from.y));
  }

  /// This, then scaled about [o] by [kx] along [ax] and [ky] along [dn] (unit, at right angles).
  Affine scaledAbout(V2 o, V2 ax, V2 dn, double kx, double ky) {
    if (kx == 1 && ky == 1) return this;
    // S = I + (kx-1) ax axᵀ + (ky-1) dn dnᵀ
    final s00 = 1 + (kx - 1) * ax.x * ax.x + (ky - 1) * dn.x * dn.x;
    final s01 = (kx - 1) * ax.x * ax.y + (ky - 1) * dn.x * dn.y;
    final s11 = 1 + (kx - 1) * ax.y * ax.y + (ky - 1) * dn.y * dn.y;
    final na = s00 * a + s01 * c, nb = s00 * b + s01 * d;
    final nc = s01 * a + s11 * c, nd = s01 * b + s11 * d;
    final t = V2(tx, ty) - o;
    return Affine(na, nb, nc, nd, o.x + s00 * t.x + s01 * t.y, o.y + s01 * t.x + s11 * t.y);
  }

  /// Best affine taking points [p] to [q] (least squares).
  factory Affine.fit(List<V2> p, List<V2> q) {
    // normal equations for [x y 1] -> qx and -> qy
    var sxx = 0.0, sxy = 0.0, sx = 0.0, syy = 0.0, sy = 0.0;
    final n = p.length.toDouble();
    var bx0 = 0.0, bx1 = 0.0, bx2 = 0.0, by0 = 0.0, by1 = 0.0, by2 = 0.0;
    for (var i = 0; i < p.length; i++) {
      final x = p[i].x, y = p[i].y;
      sxx += x * x;
      sxy += x * y;
      sx += x;
      syy += y * y;
      sy += y;
      bx0 += x * q[i].x;
      bx1 += y * q[i].x;
      bx2 += q[i].x;
      by0 += x * q[i].y;
      by1 += y * q[i].y;
      by2 += q[i].y;
    }
    final m = [sxx, sxy, sx, sxy, syy, sy, sx, sy, n];
    final rx = _solve3(m, [bx0, bx1, bx2], const [1, 0, 0]), ry = _solve3(m, [by0, by1, by2], const [0, 1, 0]);
    return Affine(rx[0], rx[1], ry[0], ry[1], rx[2], ry[2]);
  }
}

/// Solves m·x = b (3x3); [fallback] when m cannot be inverted.
List<double> _solve3(List<double> m, List<double> b, List<double> fallback) {
  double det(List<double> a) =>
      a[0] * (a[4] * a[8] - a[5] * a[7]) - a[1] * (a[3] * a[8] - a[5] * a[6]) + a[2] * (a[3] * a[7] - a[4] * a[6]);
  final d = det(m);
  if (d.abs() < 1e-9) return fallback;
  List<double> col(int k) => [
    for (var i = 0; i < 9; i++) i % 3 == k ? b[i ~/ 3] : m[i],
  ];
  return [det(col(0)) / d, det(col(1)) / d, det(col(2)) / d];
}

class Skeleton {
  final List<V2> g; // joints in garment pixels
  final List<V2> t; // where they go on the body
  final double s; // garment pixels -> photo pixels
  final bool skirt;

  /// A flat-lay top: its body's left and right edge and the armpit row (garment pixels); what is
  /// outside the body above the armpit is sleeve.
  final double? bodyL, bodyR, armpitY;
  Skeleton(this.g, this.t, this.s, {this.skirt = false, this.bodyL, this.bodyR, this.armpitY});
}

/// Skeleton for a top, dress or outer layer. [strapless]: a flat top with nothing over the
/// shoulders (a tube top): its top edge goes across the chest, under the arms, not at the
/// shoulders.
Skeleton topSkeleton(GarmentMask m, List<V2> body, [List<V2>? wearer, bool strapless = false]) {
  final f = BodyFrame(body);
  final t = [...body];
  if (wearer != null) {
    // cut from a worn photo: its wearer's joints are the skeleton
    final g = [...wearer];
    // the scale from the shoulders; a wearer turned sideways shows narrow shoulders (seen fully
    // side-on, none at all), so it stays within reach of the scale from the torso's length
    final gSpan = (g[jLS] - g[jRS]).len;
    final gTorso = ((g[jLH] + g[jRH]) / 2 - (g[jLS] + g[jRS]) / 2).len;
    final byTorso = f.torso / math.max(1.0, gTorso);
    final bySpan = gSpan >= 0.35 * gTorso ? (body[jLS] - body[jRS]).len / math.max(1.0, gSpan) : byTorso;
    final s = bySpan.clamp(0.6 * byTorso, 1.8 * byTorso);
    return Skeleton(g, t, s);
  }
  final (top, bot, xl, xr, sleeveDirs, armpit) = m._keep('flatTop', () => _flatTop(m));
  final hh = (bot - top).toDouble();
  final cols = m.columns;
  final cx = (xl + xr) / 2;
  const wide = 1.24; // shoulder seams sit outside the joint centres
  t[jLS] = f.ms + f.across * (f.shW * wide / 2);
  t[jRS] = f.ms - f.across * (f.shW * wide / 2);
  var s = f.shW * wide / math.max(1.0, xr - xl);
  s = math.min(s, 2.6 * f.shW / math.max(1, cols.last - cols.first)); // never wider than a body with its arms out
  // where the shoulder line falls on the garment: just below its top (the collar and shoulder
  // slope above it); a strapless top's top edge is a fifth of the torso below the shoulders
  final shY = strapless ? top - 0.2 * f.torso / s : top + 0.09 * hh;
  final g = List<V2>.filled(jointCount, const V2(0, 0));
  g[jLS] = V2(xr, shY);
  g[jRS] = V2(xl, shY);
  final gm = V2(cx, shY), ax = f.across, dn = f.dn;
  V2 toG(V2 p) {
    final d = p - f.ms;
    return gm + V2(d.dot(ax), d.dot(dn)) / s;
  }

  g[jLH] = toG(body[jLH]);
  g[jRH] = toG(body[jRH]);
  for (final (sh, el, wr, k) in const [(jLS, jLE, jLW, 0), (jRS, jRE, jRW, 1)]) {
    var dir = sleeveDirs[k];
    if (dir == null) {
      // sleeveless: nothing to swing, keep the body's own arm direction
      final d = (body[el] - t[sh]).unit;
      dir = V2(d.dot(ax), d.dot(dn)).unit;
    }
    g[el] = g[sh] + dir * ((body[el] - t[sh]).len / s);
    g[wr] = g[el] + dir * ((body[wr] - body[el]).len / s);
  }
  return Skeleton(g, t, s, bodyL: xl, bodyR: xr, armpitY: armpit);
}

/// What a flat-lay top's shape says, whatever the body: its first and last row, its body's left
/// and right edge, which way each sleeve points (null: sleeveless) and the armpit row.
(int, int, double, double, List<V2?>, double) _flatTop(GarmentMask m) {
  final rows = m.rowRange!;
  final top = rows.$1, bot = rows.$2, hh = (bot - top).toDouble();
  final cols = m.columns;
  final cx0 = cols.reduce((a, b) => a + b) / cols.length;
  final ls = <double>[], rs = <double>[];
  for (final k in const [0.6, 0.66, 0.72, 0.78, 0.84, 0.9]) {
    final r = centreRun(m, top + k * hh, cx0);
    if (r != null) {
      ls.add(r.$1);
      rs.add(r.$2);
    }
  }
  // (a cutout whose lower rows hold nothing in the middle: its outermost columns stand in)
  var xl = ls.isEmpty ? cols.first.toDouble() : _median(ls), xr = rs.isEmpty ? cols.last.toDouble() : _median(rs);
  // a shirt on a hanger with its sleeves hanging down against its sides: the sleeves end above
  // the hem, and below their cuffs it is the body alone, much narrower
  if (sleevesAlongBody(m, top, bot, cx0) case (final bl, final br)) {
    xl = bl;
    xr = br;
  }
  final shY = top + 0.09 * hh;
  final area = m.area;
  final margin = (0.03 * m.w).toInt();
  final dirs = <V2?>[];
  for (final (side, sx) in [(1, xr), (-1, xl)]) {
    // the sleeve: garment pixels beyond the body's side; it points at its far end
    final shoulder = V2(sx, shY);
    final x0 = side > 0 ? xr.toInt() + margin : 0, x1 = side > 0 ? m.w : math.max(0, xl.toInt() - margin);
    final d2 = <double>[], px = <double>[], py = <double>[];
    for (var y = 0; y < m.h; y++) {
      for (var x = x0; x < x1; x++) {
        if (m.a[y * m.w + x] != 0) {
          final dx = x - shoulder.x, dy = y - shoulder.y;
          px.add(dx);
          py.add(dy);
          d2.add(dx * dx + dy * dy);
        }
      }
    }
    V2? dir;
    if (d2.length > 0.01 * area) {
      final k = math.max(1, d2.length ~/ 50);
      final sorted = [...d2]..sort();
      final cut = sorted[sorted.length - k];
      var sx = 0.0, sy = 0.0, n = 0;
      for (var i = 0; i < d2.length && n < k; i++) {
        if (d2[i] > cut) {
          sx += px[i];
          sy += py[i];
          n++;
        }
      }
      for (var i = 0; i < d2.length && n < k; i++) {
        if (d2[i] == cut) {
          sx += px[i];
          sy += py[i];
          n++;
        }
      }
      final far = V2(sx / n, sy / n);
      if (far.len > 0.08 * m.w) dir = far.unit;
    }
    dirs.add(dir);
  }
  // the armpit: the first row below the shoulders no wider than the body (plus a little)
  var armpit = top + 0.35 * hh;
  for (var y = shY.ceil(); y < bot; y++) {
    final xs = m.rowXs(y);
    if (xs.isNotEmpty && xs.last - xs.first <= (xr - xl) * 1.12) {
      armpit = y.toDouble();
      break;
    }
  }
  return (top, bot, xl, xr, dirs, armpit);
}

/// A top whose sleeves hang down against its sides (on a hanger) and end above its hem: its body's
/// left and right edge, from the rows below the cuffs; null when it is not one. Below the cuffs
/// the body alone shows, its sides straight (the same width for a stretch), and just above them
/// it steps out to body and sleeves together: laid out, a sleeve is a fifth to a third of the
/// body's width, so the body is 0.45 to 0.7 of that. Measured at the step itself, wherever the
/// cuffs end. (A curved shirt-tail hem narrows bit by bit, with no straight stretch; a hem band or
/// a blouson's waist narrows it less; a sash hanging below the hem is far narrower.)
(double, double)? sleevesAlongBody(GarmentMask m, int top, int bot, double cx) {
  final hh = (bot - top).toDouble();
  if (hh < 20) return null;
  (double, double)? at(int y) => centreRun(m, y, cx);
  // the body's width at the very bottom (just above the hem's own edge)
  final y1 = (top + 0.985 * hh).round();
  final base = at(y1);
  if (base == null) return null;
  final b = base.$2 - base.$1;
  if (b < 4) return null;
  // up from there while the sides stay where they are: the straight stretch below the cuffs
  var y = y1;
  while (y > top) {
    final r = at(y - 1);
    if (r == null || (r.$1 - base.$1).abs() > 0.04 * b || (r.$2 - base.$2).abs() > 0.04 * b) break;
    y--;
  }
  if (y1 - y < 0.06 * hh || y - top < 0.3 * hh) return null;
  // and just above it, the cuffs: out to body and sleeves together, on both sides
  final step = at((y - 0.03 * hh).round());
  if (step == null) return null;
  final all = step.$2 - step.$1;
  if (b > 0.7 * all || b < 0.45 * all) return null;
  final left = base.$1 - step.$1, right = step.$2 - base.$2;
  if (left < 0.25 * (all - b) || right < 0.25 * (all - b)) return null;
  return base;
}

double _median(List<double> v) {
  final s = [...v]..sort();
  return s.length.isOdd ? s[s.length ~/ 2] : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
}

/// Skeleton for trousers, shorts or a skirt.
Skeleton bottomSkeleton(GarmentMask m, List<V2> body) {
  final f = BodyFrame(body);
  final rows = m.rowRange!;
  final top = rows.$1, bot = rows.$2, hh = (bot - top).toDouble();
  final (wl, wr, hem) = m._keep('bottom', () {
    var xs = m.rowXs(top + 0.04 * hh);
    if (xs.isEmpty) xs = m.columns;
    return (xs.first.toDouble(), xs.last.toDouble(), legRuns(m, bot - 0.03 * hh, 0.02 * m.w));
  });
  final c = (wl + wr) / 2;
  final s = f.waistW / math.max(1.0, wr - wl);
  final hip = (body[jLH] - body[jRH]).len;
  final g = List<V2>.filled(jointCount, const V2(0, 0));
  final hy = top + 0.12 * f.torso / s; // hip joints sit a little below the waistband
  final hx = math.max(hip, 0.5 * f.waistW / 1.75) / 2 / s;
  g[jLH] = V2(c + hx, hy);
  g[jRH] = V2(c - hx, hy);
  for (final (hp, kn, an, side) in const [(jLH, jLK, jLA, 1), (jRH, jRK, jRA, -1)]) {
    final thigh = (body[kn] - body[hp]).len / s, shin = (body[an] - body[kn]).len / s;
    var d = const V2(0, 1);
    var fz = 1.0;
    if (hem != null) {
      final r = side > 0 ? hem.$2 : hem.$1;
      final end = V2((r.$1 + r.$2) / 2, bot.toDouble());
      d = (end - g[hp]).unit;
      // longer than the leg: end at the ankle, not past it
      fz = math.max(1.0, (end - g[hp]).len / (1.02 * (thigh + shin)));
    }
    g[kn] = g[hp] + d * (thigh * fz);
    g[an] = g[kn] + d * (shin * fz);
  }
  g[jLS] = g[jLH] - V2(0, f.torso / s);
  g[jRS] = g[jRH] - V2(0, f.torso / s);
  return Skeleton(g, [...body], s, skirt: hem == null);
}

double _segDist(V2 p, V2 a, V2 b) {
  final ab = b - a;
  final t = ((p - a).dot(ab) / math.max(1e-9, ab.dot(ab))).clamp(0.0, 1.0);
  return (p - (a + ab * t)).len;
}

/// Distance from [p] to a convex quad (0 inside).
double _quadDist(V2 p, List<V2> q) {
  var pos = 0, neg = 0;
  for (var i = 0; i < 4; i++) {
    final a = q[i], b = q[(i + 1) % 4];
    final cr = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
    if (cr > 0) pos++;
    if (cr < 0) neg++;
  }
  if (pos == 0 || neg == 0) return 0;
  var d = double.infinity;
  for (var i = 0; i < 4; i++) {
    d = math.min(d, _segDist(p, q[i], q[(i + 1) % 4]));
  }
  return d;
}

/// A garment as triangles: where each corner is in the cutout ([src]) and on the photo ([dst]).
class FitMesh {
  final Float32List src, dst;
  final Uint16List indices;
  final Skeleton skeleton;
  final int nx, ny;
  final double step;

  /// For a top: how far along each arm (person's left, right) the sleeve reaches, in photo
  /// pixels from the shoulder seam; 0 for no sleeve.
  final List<double> sleeve;
  FitMesh(this.src, this.dst, this.indices, this.skeleton, {this.nx = 0, this.ny = 0, this.step = 1, this.sleeve = const [0, 0]});

  /// Where a point of the cutout lands on the photo (between grid corners, bilinear).
  V2 map(double x, double y) {
    final fi = (x / step).clamp(0.0, nx - 1.001), fj = (y / step).clamp(0.0, ny - 1.001);
    final i = fi.floor(), j = fj.floor(), u = fi - i, v = fj - j;
    final a = (j * nx + i) * 2, b = a + 2, c = a + nx * 2, d = c + 2;
    double lerp(int o) =>
        (dst[a + o] * (1 - u) + dst[b + o] * u) * (1 - v) + (dst[c + o] * (1 - u) + dst[d + o] * u) * v;
    return V2(lerp(0), lerp(1));
  }
}

/// How far along the arm a sleeve reaches, walking the wearer's arm (garment pixels) and turning
/// it into a distance along the body's arm (photo pixels).
double _sleeveReach(GarmentMask m, List<V2> g, List<V2> t, int sh, int el, int wr) {
  final segs = [(g[sh], g[el], t[sh], t[el]), (g[el], g[wr], t[el], t[wr]), (g[wr], g[wr] + (g[wr] - g[el]) * 0.5, t[wr], t[wr] + (t[wr] - t[el]) * 0.5)];
  var reach = 0.0, miss = 0;
  var entered = false; // the walk starts at the shoulder seam, which may be just outside the garment (a wide neckline)
  for (final (a, b, ta, tb) in segs) {
    final len = (b - a).len, tlen = (tb - ta).len;
    if (len < 1) continue;
    final steps = math.max(4, (len / 3).ceil());
    for (var k = 1; k <= steps; k++) {
      final p = a + (b - a) * (k / steps);
      final x = p.x.round(), y = p.y.round();
      final inside = x >= 0 && y >= 0 && x < m.w && y < m.h && m.a[y * m.w + x] != 0;
      if (inside) {
        entered = true;
        miss = 0;
        reach += tlen / steps;
      } else if (!entered && reach < 0.35 * (t[el] - t[sh]).len) {
        reach += tlen / steps;
      } else if (++miss > 2) {
        return math.max(0, reach - tlen / steps * 2);
      } else {
        reach += tlen / steps;
      }
    }
  }
  return reach;
}

/// Fit one garment to [body]. [lower] for trousers and skirts; [wearer] are the joints of the
/// person in the photo the cutout came from (in cutout pixels), when known.
///
/// [widen] and [lengthen] make the garment's body a little bigger than its own proportions (to
/// cover clothes the person is wearing in the photo); 1 keeps it as it is.
FitMesh fitGarment(GarmentMask m, List<V2> body, {required bool lower, List<V2>? wearer, int cells = 26, double widen = 1, double lengthen = 1, bool strapless = false}) {
  final w = m.w, h = m.h;
  final sk = lower ? bottomSkeleton(m, body) : topSkeleton(m, body, wearer, strapless);
  final g = sk.g, t = sk.t, s = sk.s;
  final step = math.max(w, h) / cells;
  final nx = (w / step).ceil() + 1, ny = (h / step).ceil() + 1;
  final bones = <(double Function(V2), Affine)>[];
  if (lower) {
    // the waistband follows the hip line
    final u = (t[jLH] - t[jRH]).unit;
    var v = u.perp;
    if (v.y < 0) v = v * -1;
    final pelvis = Affine.frame(u, v, s, (g[jLH] + g[jRH]) / 2, (t[jLH] + t[jRH]) / 2).scaledAbout((t[jLH] + t[jRH]) / 2, u, v, widen, 1);
    if (sk.skirt) {
      bones.add(((_) => 0.0, pelvis));
    } else {
      final band = [g[jRH] + V2(-2.0 * w, 0), g[jLH] + V2(2.0 * w, 0), V2(g[jLH].x + 2 * w, -h.toDouble()), V2(g[jRH].x - 2 * w, -h.toDouble())];
      bones.add(((p) => _quadDist(p, band), pelvis));
      for (final (hp, kn, an) in const [(jLH, jLK, jLA), (jRH, jRK, jRA)]) {
        bones.add(((p) => _segDist(p, g[hp], g[kn]), Affine.limb(g[hp], g[kn], t[hp], t[kn], s * widen)));
        final ext = g[an] + (g[an] - g[kn]).unit * h.toDouble(); // the hem below the ankle follows the shin
        bones.add(((p) => _segDist(p, g[kn], ext), Affine.limb(g[kn], g[an], t[kn], t[an], s * widen)));
      }
    }
  } else {
    Affine torso;
    if (wearer == null) {
      // flat-lay: the garment keeps its own proportions
      final f = BodyFrame(body);
      torso = Affine.frame(f.across, f.dn, s, (g[jLS] + g[jRS]) / 2, f.ms);
    } else {
      const idx = [jLS, jRS, jLH, jRH];
      torso = Affine.fit([for (final i in idx) g[i]], [for (final i in idx) t[i]]);
      // a wearer seen side-on (shoulders almost on top of each other) makes that fit blow up:
      // then the torso just follows the line from shoulders to hips
      final ax = V2(torso.a, torso.c).len, dy = V2(torso.b, torso.d).len;
      if (!(ax > 0.25 * s && ax < 4 * s && dy > 0.25 * s && dy < 4 * s)) {
        torso = Affine.limb((g[jLS] + g[jRS]) / 2, (g[jLH] + g[jRH]) / 2, (t[jLS] + t[jRS]) / 2, (t[jLH] + t[jRH]) / 2, s);
      }
    }
    if (widen != 1 || lengthen != 1) {
      final f = BodyFrame(body);
      torso = torso.scaledAbout(f.ms, f.across, f.dn, widen, lengthen);
    }
    // the torso owns everything between the shoulders, down past the hem
    final dnG = ((g[jLH] + g[jRH]) / 2 - (g[jLS] + g[jRS]) / 2).unit;
    final hd = h.toDouble();
    final quad = [g[jRS] - dnG * hd, g[jLS] - dnG * hd, g[jLS] + dnG * (3 * hd), g[jRS] + dnG * (3 * hd)];
    // a flat-lay's sleeves belong to the arms and its body to the torso, with a short blend
    // between them (otherwise sleeves near the shoulder stay spread out like wings)
    final bl = sk.bodyL, br = sk.bodyR, ap = sk.armpitY;
    final penalty = 0.35 * math.max(w, h), blend = 0.015 * math.max(w, h);
    double sleeveness(V2 p) {
      if (bl == null || br == null || ap == null) return 0.5;
      final out = math.max(bl - p.x, p.x - br);
      if (out <= 0) return 0;
      final across = (out / blend).clamp(0.0, 1.0);
      final down = p.y <= ap ? 1.0 : (1 - (p.y - ap) / blend).clamp(0.0, 1.0);
      return across * down;
    }

    final flat = bl != null;
    bones.add(((p) => _quadDist(p, quad) + (flat ? sleeveness(p) * penalty : 0), torso));
    for (final (sh, el, wr) in const [(jLS, jLE, jLW), (jRS, jRE, jRW)]) {
      double arm(V2 p) => flat ? (1 - sleeveness(p)) * penalty : 0;
      bones.add(((p) => _segDist(p, g[sh], g[el]) + arm(p), Affine.limb(g[sh], g[el], t[sh], t[el], s)));
      final ext = g[wr] + (g[wr] - g[el]).unit * hd; // a cuff past the wrist follows the forearm
      bones.add(((p) => _segDist(p, g[el], ext) + arm(p), Affine.limb(g[el], g[wr], t[el], t[wr], s)));
    }
  }
  final r = 0.04 * math.max(w, h);
  final src = Float32List(nx * ny * 2), dst = Float32List(nx * ny * 2);
  final wts = Float64List(bones.length);
  for (var j = 0; j < ny; j++) {
    for (var i = 0; i < nx; i++) {
      final p = V2(i * step, j * step);
      var sum = 0.0;
      for (var k = 0; k < bones.length; k++) {
        final d = bones[k].$1(p) + r;
        final d2 = d * d;
        wts[k] = 1 / (d2 * d2);
        sum += wts[k];
      }
      var ox = 0.0, oy = 0.0;
      for (var k = 0; k < bones.length; k++) {
        final q = bones[k].$2.apply(p);
        ox += q.x * wts[k] / sum;
        oy += q.y * wts[k] / sum;
      }
      final at = (j * nx + i) * 2;
      src[at] = p.x;
      src[at + 1] = p.y;
      dst[at] = ox;
      dst[at + 1] = oy;
    }
  }
  // only cells that hold some garment
  final idx = m._keep('cells$cells', () => _cells(m, nx, ny, step));
  final sleeve = lower ? const [0.0, 0.0] : [_sleeveReach(m, g, t, jLS, jLE, jLW), _sleeveReach(m, g, t, jRS, jRE, jRW)];
  return FitMesh(src, dst, idx, sk, nx: nx, ny: ny, step: step, sleeve: sleeve);
}

/// Triangles of the grid cells that hold some garment.
Uint16List _cells(GarmentMask m, int nx, int ny, double step) {
  final w = m.w, h = m.h;
  final idx = <int>[];
  for (var j = 0; j < ny - 1; j++) {
    for (var i = 0; i < nx - 1; i++) {
      final x0 = (i * step).toInt(), y0 = (j * step).toInt();
      final x1 = math.min(w, ((i + 1) * step + 1).toInt()), y1 = math.min(h, ((j + 1) * step + 1).toInt());
      if (x0 >= w || y0 >= h) continue;
      var any = false;
      // (two pixels of slack, so a soft edge just inside a neighbouring cell is still drawn)
      for (var y = math.max(0, y0 - 2); y < math.min(h, y1 + 2) && !any; y++) {
        for (var x = math.max(0, x0 - 2); x < math.min(w, x1 + 2); x++) {
          if (m.a[y * w + x] != 0) {
            any = true;
            break;
          }
        }
      }
      if (!any) continue;
      final a = j * nx + i, b = a + 1, c = a + nx, d = c + 1;
      idx.addAll([a, b, c, b, d, c]);
    }
  }
  return Uint16List.fromList(idx);
}
