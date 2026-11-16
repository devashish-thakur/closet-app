// Low-level image operations on typed lists. Pure Dart (no Flutter), so the same code runs in a
// background isolate on the phone and in plain `dart test`.
import 'dart:math' as math;
import 'dart:typed_data';

/// 0/1 per pixel, row-major, w*h.
typedef Mask = Uint8List;

class RGBImage {
  final int w, h;
  final Uint8List rgb; // 3 bytes per pixel
  RGBImage(this.w, this.h, this.rgb);
}

int clamp8(num v) {
  final r = v.round();
  return r < 0 ? 0 : (r > 255 ? 255 : r);
}

// ---------------------------------------------------------------- resizing
/// Bilinear resize of one float plane.
Float32List resizePlane(Float32List src, int w, int h, int nw, int nh) {
  final out = Float32List(nw * nh);
  final sx = w / nw, sy = h / nh;
  for (var y = 0; y < nh; y++) {
    final fy = math.max(0.0, (y + 0.5) * sy - 0.5);
    final y0 = math.min(h - 1, fy.floor()), y1 = math.min(h - 1, y0 + 1);
    final ty = fy - y0;
    for (var x = 0; x < nw; x++) {
      final fx = math.max(0.0, (x + 0.5) * sx - 0.5);
      final x0 = math.min(w - 1, fx.floor()), x1 = math.min(w - 1, x0 + 1);
      final tx = fx - x0;
      final a = src[y0 * w + x0], b = src[y0 * w + x1], c = src[y1 * w + x0], d = src[y1 * w + x1];
      out[y * nw + x] = (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty;
    }
  }
  return out;
}

/// Area-averaging (when shrinking) or bilinear (when growing) resize of an RGB image.
RGBImage resizeRGB(RGBImage img, int nw, int nh) {
  final w = img.w, h = img.h, rgb = img.rgb;
  final out = Uint8List(nw * nh * 3);
  if (nw <= w && nh <= h) {
    final sx = w / nw, sy = h / nh;
    for (var y = 0; y < nh; y++) {
      final ys = (y * sy).floor();
      final ye = math.max(ys + 1, math.min(h, ((y + 1) * sy).floor()));
      for (var x = 0; x < nw; x++) {
        final xs = (x * sx).floor();
        final xe = math.max(xs + 1, math.min(w, ((x + 1) * sx).floor()));
        var r = 0, g = 0, b = 0, n = 0;
        for (var yy = ys; yy < ye; yy++) {
          var i = (yy * w + xs) * 3;
          for (var xx = xs; xx < xe; xx++, i += 3) {
            r += rgb[i];
            g += rgb[i + 1];
            b += rgb[i + 2];
            n++;
          }
        }
        final o = (y * nw + x) * 3;
        out[o] = clamp8(r / n);
        out[o + 1] = clamp8(g / n);
        out[o + 2] = clamp8(b / n);
      }
    }
    return RGBImage(nw, nh, out);
  }
  for (var c = 0; c < 3; c++) {
    final plane = Float32List(w * h);
    for (var i = 0; i < w * h; i++) {
      plane[i] = rgb[i * 3 + c].toDouble();
    }
    final r = resizePlane(plane, w, h, nw, nh);
    for (var i = 0; i < nw * nh; i++) {
      out[i * 3 + c] = clamp8(r[i]);
    }
  }
  return RGBImage(nw, nh, out);
}

// ---------------------------------------------------------------- distance transform & morphology
const double _inf = 1e20;

void _edt1d(Float64List f, int n, Float64List d, Int32List v, Float64List z) {
  var k = 0;
  v[0] = 0;
  z[0] = -_inf;
  z[1] = _inf;
  for (var q = 1; q < n; q++) {
    var s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
    while (s <= z[k]) {
      k--;
      s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
    }
    k++;
    v[k] = q;
    z[k] = s;
    z[k + 1] = _inf;
  }
  k = 0;
  for (var q = 0; q < n; q++) {
    while (z[k + 1] < q) {
      k++;
    }
    d[q] = (q - v[k]) * (q - v[k]) + f[v[k]];
  }
}

/// Squared Euclidean distance from every pixel to the nearest pixel where `feature` is set.
Float64List sqDistanceTo(Mask feature, int w, int h) {
  final n = math.max(w, h);
  final f = Float64List(n), d = Float64List(n), z = Float64List(n + 1);
  final v = Int32List(n);
  final grid = Float64List(w * h);
  for (var i = 0; i < w * h; i++) {
    grid[i] = feature[i] != 0 ? 0 : _inf;
  }
  for (var x = 0; x < w; x++) {
    for (var y = 0; y < h; y++) {
      f[y] = grid[y * w + x];
    }
    _edt1d(f, h, d, v, z);
    for (var y = 0; y < h; y++) {
      grid[y * w + x] = d[y];
    }
  }
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      f[x] = grid[row + x];
    }
    _edt1d(f, w, d, v, z);
    for (var x = 0; x < w; x++) {
      grid[row + x] = d[x];
    }
  }
  return grid;
}

/// Distance (not squared) to the nearest unset pixel, i.e. depth inside the mask.
Float32List depthInside(Mask m, int w, int h) {
  final W = w + 2, H = h + 2;
  final inv = Uint8List(W * H)..fillRange(0, W * H, 1);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      inv[(y + 1) * W + x + 1] = m[y * w + x] != 0 ? 0 : 1;
    }
  }
  final d = sqDistanceTo(inv, W, H);
  final out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      out[y * w + x] = math.sqrt(d[(y + 1) * W + x + 1]);
    }
  }
  return out;
}

Mask copyMask(Mask m) => Uint8List.fromList(m);

/// Bounding box [x0, y0, x1, y1] (inclusive) of the set pixels, or null when empty.
List<int>? maskBox(Mask m, int w, int h) {
  var x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    var lo = -1, hi = -1;
    for (var x = 0; x < w; x++) {
      if (m[row + x] != 0) {
        if (lo < 0) lo = x;
        hi = x;
      }
    }
    if (lo < 0) continue;
    if (y < y0) y0 = y;
    y1 = y;
    if (lo < x0) x0 = lo;
    if (hi > x1) x1 = hi;
  }
  return x1 < 0 ? null : [x0, y0, x1, y1];
}

Uint8List _crop(Mask m, int w, int cx0, int cy0, int cw, int ch) {
  final o = Uint8List(cw * ch);
  for (var y = 0; y < ch; y++) {
    o.setRange(y * cw, (y + 1) * cw, m, (y + cy0) * w + cx0);
  }
  return o;
}

/// Grow a mask by a disc of radius r. Works on the mask's bounding box plus r only: the result
/// is identical to a whole-image distance transform, at a fraction of the cost for small regions.
Mask dilate(Mask m, int w, int h, num r) {
  if (r <= 0) return copyMask(m);
  final out = Uint8List(w * h);
  final b = maskBox(m, w, h);
  if (b == null) return out;
  final pad = r.ceil() + 1;
  final cx0 = math.max(0, b[0] - pad), cy0 = math.max(0, b[1] - pad);
  final cx1 = math.min(w - 1, b[2] + pad), cy1 = math.min(h - 1, b[3] + pad);
  final cw = cx1 - cx0 + 1, ch = cy1 - cy0 + 1;
  final d = sqDistanceTo(_crop(m, w, cx0, cy0, cw, ch), cw, ch);
  final rr = r * r + 0.5;
  for (var y = 0; y < ch; y++) {
    final o = (y + cy0) * w + cx0, c = y * cw;
    for (var x = 0; x < cw; x++) {
      if (d[c + x] <= rr) out[o + x] = 1;
    }
  }
  return out;
}

/// Shrink a mask by a disc of radius r (bounding box plus a one-pixel ring of background).
Mask erode(Mask m, int w, int h, num r) {
  if (r <= 0) return copyMask(m);
  final out = Uint8List(w * h);
  final b = maskBox(m, w, h);
  if (b == null) return out;
  final cx0 = math.max(0, b[0] - 1), cy0 = math.max(0, b[1] - 1);
  final cx1 = math.min(w - 1, b[2] + 1), cy1 = math.min(h - 1, b[3] + 1);
  final cw = cx1 - cx0 + 1, ch = cy1 - cy0 + 1;
  final inv = _crop(m, w, cx0, cy0, cw, ch);
  for (var i = 0; i < inv.length; i++) {
    inv[i] = inv[i] != 0 ? 0 : 1;
  }
  final d = sqDistanceTo(inv, cw, ch);
  final rr = r * r + 0.5;
  for (var y = 0; y < ch; y++) {
    final o = (y + cy0) * w + cx0, c = y * cw;
    for (var x = 0; x < cw; x++) {
      if (inv[c + x] == 0 && d[c + x] > rr) out[o + x] = 1;
    }
  }
  return out;
}

Mask closeMask(Mask m, int w, int h, num r) => erode(dilate(m, w, h, r), w, h, r);
Mask openMask(Mask m, int w, int h, num r) => dilate(erode(m, w, h, r), w, h, r);

// ---------------------------------------------------------------- mask algebra
Mask and(Mask a, Mask b) {
  final o = Uint8List(a.length);
  for (var i = 0; i < a.length; i++) {
    o[i] = a[i] & b[i];
  }
  return o;
}

Mask or(Mask a, Mask b) {
  final o = Uint8List(a.length);
  for (var i = 0; i < a.length; i++) {
    o[i] = a[i] | b[i];
  }
  return o;
}

Mask not(Mask a) {
  final o = Uint8List(a.length);
  for (var i = 0; i < a.length; i++) {
    o[i] = a[i] != 0 ? 0 : 1;
  }
  return o;
}

Mask andNot(Mask a, Mask b) {
  final o = Uint8List(a.length);
  for (var i = 0; i < a.length; i++) {
    o[i] = a[i] != 0 && b[i] == 0 ? 1 : 0;
  }
  return o;
}

int count(Mask a) {
  var n = 0;
  for (var i = 0; i < a.length; i++) {
    n += a[i];
  }
  return n;
}

bool any(Mask a) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != 0) return true;
  }
  return false;
}

Mask threshold(Float32List p, double t) {
  final o = Uint8List(p.length);
  for (var i = 0; i < p.length; i++) {
    o[i] = p[i] > t ? 1 : 0;
  }
  return o;
}

// ---------------------------------------------------------------- connected components
class Components {
  final int n; // number of labels including background 0
  final Int32List labels, area, x0, y0, x1, y1; // inclusive bbox
  Components(this.n, this.labels, this.area, this.x0, this.y0, this.x1, this.y1);
}

Components components(Mask m, int w, int h, [int connectivity = 8]) {
  final labels = Int32List(w * h);
  final parent = <int>[0];
  int find(int a) {
    while (parent[a] != a) {
      parent[a] = parent[parent[a]];
      a = parent[a];
    }
    return a;
  }

  void union(int a, int b) {
    a = find(a);
    b = find(b);
    if (a != b) {
      if (a < b) {
        parent[b] = a;
      } else {
        parent[a] = b;
      }
    }
  }

  var next = 1;
  final nb = List<int>.filled(4, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (m[i] == 0) continue;
      var k = 0;
      if (x > 0 && m[i - 1] != 0) nb[k++] = labels[i - 1];
      if (y > 0 && m[i - w] != 0) nb[k++] = labels[i - w];
      if (connectivity == 8 && y > 0) {
        if (x > 0 && m[i - w - 1] != 0) nb[k++] = labels[i - w - 1];
        if (x < w - 1 && m[i - w + 1] != 0) nb[k++] = labels[i - w + 1];
      }
      if (k == 0) {
        labels[i] = next;
        parent.add(next);
        next++;
      } else {
        var mn = nb[0];
        for (var j = 0; j < k; j++) {
          mn = math.min(mn, find(nb[j]));
        }
        labels[i] = mn;
        for (var j = 0; j < k; j++) {
          union(mn, nb[j]);
        }
      }
    }
  }
  final remap = Int32List(next);
  var n = 1;
  for (var l = 1; l < next; l++) {
    if (find(l) == l) remap[l] = n++;
  }
  for (var l = 1; l < next; l++) {
    remap[l] = remap[find(l)];
  }
  final area = Int32List(n);
  final x0 = Int32List(n)..fillRange(0, n, w);
  final y0 = Int32List(n)..fillRange(0, n, h);
  final x1 = Int32List(n)..fillRange(0, n, -1);
  final y1 = Int32List(n)..fillRange(0, n, -1);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (labels[i] == 0) continue;
      final l = remap[labels[i]];
      labels[i] = l;
      area[l]++;
      if (x < x0[l]) x0[l] = x;
      if (x > x1[l]) x1[l] = x;
      if (y < y0[l]) y0[l] = y;
      if (y > y1[l]) y1[l] = y;
    }
  }
  return Components(n, labels, area, x0, y0, x1, y1);
}

Mask labelMask(Components c, bool Function(int l) keep) {
  final ok = Uint8List(c.n);
  for (var l = 1; l < c.n; l++) {
    ok[l] = keep(l) ? 1 : 0;
  }
  final out = Uint8List(c.labels.length);
  for (var i = 0; i < out.length; i++) {
    out[i] = ok[c.labels[i]];
  }
  return out;
}

/// Labels that touch the image frame.
Set<int> borderLabels(Components c, int w, int h) {
  final s = <int>{};
  for (var x = 0; x < w; x++) {
    s.add(c.labels[x]);
    s.add(c.labels[(h - 1) * w + x]);
  }
  for (var y = 0; y < h; y++) {
    s.add(c.labels[y * w]);
    s.add(c.labels[y * w + w - 1]);
  }
  return s;
}

/// Keep fragments at least `rel` of the largest one.
Mask keepMajor(Mask m, int w, int h, double rel, [double absMin = 0]) {
  final c = components(m, w, h);
  var mx = 0;
  for (var l = 1; l < c.n; l++) {
    mx = math.max(mx, c.area[l]);
  }
  final lim = math.max(rel * mx, absMin);
  return labelMask(c, (l) => c.area[l] >= lim);
}

// ---------------------------------------------------------------- blur
void _boxBlurH(Float32List src, Float32List dst, int w, int h, int r) {
  final iarr = 1 / (r + r + 1);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    var acc = src[row] * (r + 1);
    for (var j = 0; j < r; j++) {
      acc += src[row + math.min(w - 1, j)];
    }
    for (var x = 0; x < w; x++) {
      acc += src[row + math.min(w - 1, x + r)] - src[row + math.max(0, x - r - 1)];
      dst[row + x] = acc * iarr;
    }
  }
}

void _boxBlurV(Float32List src, Float32List dst, int w, int h, int r) {
  final iarr = 1 / (r + r + 1);
  for (var x = 0; x < w; x++) {
    var acc = src[x] * (r + 1);
    for (var j = 0; j < r; j++) {
      acc += src[math.min(h - 1, j) * w + x];
    }
    for (var y = 0; y < h; y++) {
      acc += src[math.min(h - 1, y + r) * w + x] - src[math.max(0, y - r - 1) * w + x];
      dst[y * w + x] = acc * iarr;
    }
  }
}

/// Mean over a (2r+1)^2 window, edges replicated.
Float32List boxBlur(Float32List src, int w, int h, int r) {
  if (r < 1) return Float32List.fromList(src);
  final tmp = Float32List(w * h), out = Float32List(w * h);
  _boxBlurH(src, tmp, w, h, r);
  _boxBlurV(tmp, out, w, h, r);
  return out;
}

/// Gaussian approximated by three box blurs.
Float32List gaussBlur(Float32List src, int w, int h, double sigma) {
  if (sigma < 0.5) return Float32List.fromList(src);
  const n = 3;
  final wIdeal = math.sqrt((12 * sigma * sigma / n) + 1);
  var wl = wIdeal.floor();
  if (wl % 2 == 0) wl--;
  final wu = wl + 2;
  final mIdeal = (12 * sigma * sigma - n * wl * wl - 4 * n * wl - 3 * n) / (-4 * wl - 4);
  final m = mIdeal.round();
  var cur = src;
  for (var i = 0; i < n; i++) {
    cur = boxBlur(cur, w, h, ((i < m ? wl : wu) - 1) ~/ 2);
  }
  return cur;
}

// ---------------------------------------------------------------- colour
double _lin(double c) {
  c /= 255;
  return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _f(double t) => t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;

List<double> rgbToLab(num r, num g, num b) {
  final R = _lin(r.toDouble()), G = _lin(g.toDouble()), B = _lin(b.toDouble());
  final X = _f((R * 0.4124 + G * 0.3576 + B * 0.1805) / 0.95047);
  final Y = _f(R * 0.2126 + G * 0.7152 + B * 0.0722);
  final Z = _f((R * 0.0193 + G * 0.1192 + B * 0.9505) / 1.08883);
  return [116 * Y - 16, 500 * (X - Y), 200 * (Y - Z)];
}

/// Lab image scaled to 0-255 per channel (like OpenCV's 8-bit Lab).
Uint8List labImage(RGBImage img) {
  final n = img.w * img.h;
  final out = Uint8List(n * 3);
  final cache = Int32List(1 << 18)..fillRange(0, 1 << 18, -1);
  final rgb = img.rgb;
  for (var i = 0; i < n; i++) {
    final r = rgb[i * 3], g = rgb[i * 3 + 1], b = rgb[i * 3 + 2];
    final key = ((r >> 2) << 12) | ((g >> 2) << 6) | (b >> 2);
    var packed = cache[key];
    if (packed < 0) {
      final lab = rgbToLab(r, g, b);
      final l8 = clamp8(lab[0] * 255 / 100), a8 = clamp8(lab[1] + 128), b8 = clamp8(lab[2] + 128);
      packed = (l8 << 16) | (a8 << 8) | b8;
      cache[key] = packed;
    }
    out[i * 3] = packed >> 16;
    out[i * 3 + 1] = (packed >> 8) & 255;
    out[i * 3 + 2] = packed & 255;
  }
  return out;
}

bool isSkin(int r, int g, int b) {
  final cr = 0.5 * r - 0.4187 * g - 0.0813 * b + 128;
  final cb = -0.1687 * r - 0.3313 * g + 0.5 * b + 128;
  return cr >= 135 && cr <= 180 && cb >= 85 && cb <= 135;
}

// ---------------------------------------------------------------- colour histograms
const List<int> bins = [10, 16, 16];
const int histSize = 10 * 16 * 16;

Int32List binIndex(Uint8List lab, int n) {
  final out = Int32List(n);
  for (var i = 0; i < n; i++) {
    final a = (lab[i * 3] * bins[0]) >> 8, b = (lab[i * 3 + 1] * bins[1]) >> 8, c = (lab[i * 3 + 2] * bins[2]) >> 8;
    out[i] = (a * bins[1] + b) * bins[2] + c;
  }
  return out;
}

Float32List hist(Int32List idx, Mask mask) {
  const b0 = 10, b1 = 16, b2 = 16;
  var v = Float32List(histSize);
  for (var i = 0; i < idx.length; i++) {
    if (mask[i] != 0) v[idx[i]]++;
  }
  int at(int a, int b, int c) => (a * b1 + b) * b2 + c;
  // separable 1-2-1 smoothing along each axis
  for (var ax = 0; ax < 3; ax++) {
    final o = Float32List(v.length);
    for (var a = 0; a < b0; a++) {
      for (var b = 0; b < b1; b++) {
        for (var c = 0; c < b2; c++) {
          int la = a, lb = b, lc = c, ha = a, hb = b, hc = c;
          if (ax == 0) {
            la = math.max(0, a - 1);
            ha = math.min(b0 - 1, a + 1);
          } else if (ax == 1) {
            lb = math.max(0, b - 1);
            hb = math.min(b1 - 1, b + 1);
          } else {
            lc = math.max(0, c - 1);
            hc = math.min(b2 - 1, c + 1);
          }
          o[at(a, b, c)] = (v[at(la, lb, lc)] + 2 * v[at(a, b, c)] + v[at(ha, hb, hc)]) / 4;
        }
      }
    }
    v = o;
  }
  var s = 0.0;
  for (var i = 0; i < v.length; i++) {
    s += v[i];
  }
  if (s > 0) {
    for (var i = 0; i < v.length; i++) {
      v[i] /= s;
    }
  }
  return v;
}

double overlap(Float32List a, Float32List b) {
  var s = 0.0;
  for (var i = 0; i < a.length; i++) {
    s += math.min(a[i], b[i]);
  }
  return s;
}

// ---------------------------------------------------------------- geometry
typedef Pt = List<double>; // [x, y]

Mask convexHullFill(Mask m, int w, int h) {
  final pts = <Pt>[];
  for (var y = 0; y < h; y++) {
    var lo = -1, hi = -1;
    for (var x = 0; x < w; x++) {
      if (m[y * w + x] != 0) {
        if (lo < 0) lo = x;
        hi = x;
      }
    }
    if (lo >= 0) {
      pts.add([lo.toDouble(), y.toDouble()]);
      if (hi != lo) pts.add([hi.toDouble(), y.toDouble()]);
    }
  }
  final out = Uint8List(w * h);
  if (pts.length < 3) {
    for (final p in pts) {
      out[p[1].toInt() * w + p[0].toInt()] = 1;
    }
    return out;
  }
  pts.sort((a, b) => a[0] != b[0] ? a[0].compareTo(b[0]) : a[1].compareTo(b[1]));
  double cross(Pt o, Pt a, Pt b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  final lower = <Pt>[], upper = <Pt>[];
  for (final p in pts) {
    while (lower.length >= 2 && cross(lower[lower.length - 2], lower[lower.length - 1], p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }
  for (var i = pts.length - 1; i >= 0; i--) {
    final p = pts[i];
    while (upper.length >= 2 && cross(upper[upper.length - 2], upper[upper.length - 1], p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }
  final hull = [...lower.sublist(0, lower.length - 1), ...upper.sublist(0, upper.length - 1)];
  return fillPolygon(hull, w, h);
}

/// Scanline fill of a polygon given as [x, y] vertices (pixel centres).
Mask fillPolygon(List<Pt> poly, int w, int h) {
  final out = Uint8List(w * h);
  if (poly.length < 3) return out;
  var ymin = h.toDouble(), ymax = -1.0;
  for (final p in poly) {
    ymin = math.min(ymin, p[1]);
    ymax = math.max(ymax, p[1]);
  }
  final yA = math.max(0, ymin.floor()), yB = math.min(h - 1, ymax.ceil());
  final xs = <double>[];
  for (var y = yA; y <= yB; y++) {
    final yc = y + 0.0001;
    xs.clear();
    for (var i = 0; i < poly.length; i++) {
      final p1 = poly[i], p2 = poly[(i + 1) % poly.length];
      final x1 = p1[0], y1 = p1[1], x2 = p2[0], y2 = p2[1];
      if ((y1 <= yc && y2 > yc) || (y2 <= yc && y1 > yc)) xs.add(x1 + (yc - y1) * (x2 - x1) / (y2 - y1));
    }
    xs.sort();
    for (var k = 0; k + 1 < xs.length; k += 2) {
      final a = math.max(0, (xs[k] - 0.5).ceil()), b = math.min(w - 1, (xs[k + 1] + 0.5).floor());
      for (var x = a; x <= b; x++) {
        out[y * w + x] = 1;
      }
    }
  }
  // the outline itself is part of the polygon (pixel centres on the boundary)
  for (var i = 0; i < poly.length; i++) {
    final p1 = poly[i], p2 = poly[(i + 1) % poly.length];
    final x1 = p1[0], y1 = p1[1], x2 = p2[0], y2 = p2[1];
    final steps = math.max(1, math.max((x2 - x1).abs(), (y2 - y1).abs()).ceil());
    for (var k = 0; k <= steps; k++) {
      final xi = (x1 + ((x2 - x1) * k) / steps).round(), yi = (y1 + ((y2 - y1) * k) / steps).round();
      if (xi >= 0 && yi >= 0 && xi < w && yi < h) out[yi * w + xi] = 1;
    }
  }
  return out;
}

/// Outer contour of the first component (Moore-neighbour tracing).
List<Pt> traceContour(Mask m, int w, int h) {
  var start = -1;
  for (var i = 0; i < w * h; i++) {
    if (m[i] != 0) {
      start = i;
      break;
    }
  }
  if (start < 0) return [];
  const dx = [1, 1, 0, -1, -1, -1, 0, 1], dy = [0, 1, 1, 1, 0, -1, -1, -1];
  bool inside(int x, int y) => x >= 0 && y >= 0 && x < w && y < h && m[y * w + x] == 1;
  final sx = start % w, sy = start ~/ w;
  final pts = <Pt>[
    [sx.toDouble(), sy.toDouble()],
  ];
  var x = sx, y = sy, dir = 7;
  for (var steps = 0; steps < 4 * w * h; steps++) {
    var found = false;
    for (var k = 0; k < 8; k++) {
      final d = (dir + 6 + k) % 8;
      final nx = x + dx[d], ny = y + dy[d];
      if (inside(nx, ny)) {
        x = nx;
        y = ny;
        dir = d;
        found = true;
        break;
      }
    }
    if (!found) break;
    if (x == sx && y == sy) break;
    pts.add([x.toDouble(), y.toDouble()]);
  }
  return pts;
}

/// Douglas-Peucker simplification of a closed polyline; returns indices into `pts`.
List<int> simplifyClosed(List<Pt> pts, double eps) {
  final n = pts.length;
  if (n < 4) return List<int>.generate(n, (i) => i);
  var far = 0;
  var best = -1.0;
  for (var i = 0; i < n; i++) {
    final dx = pts[i][0] - pts[0][0], dy = pts[i][1] - pts[0][1];
    final d = dx * dx + dy * dy;
    if (d > best) {
      best = d;
      far = i;
    }
  }
  final keep = Uint8List(n);
  keep[0] = 1;
  keep[far] = 1;
  // explicit stack instead of recursion (long contours)
  final stack = <List<int>>[
    [0, far],
    [far, 0],
  ];
  while (stack.isNotEmpty) {
    final seg = stack.removeLast();
    final a = seg[0], b = seg[1];
    final len = (b - a + n) % n;
    if (len < 2) continue;
    final ax = pts[a][0], ay = pts[a][1], bx = pts[b][0], by = pts[b][1];
    var L = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
    if (L == 0) L = 1;
    var md = -1.0;
    var mi = -1;
    for (var k = 1; k < len; k++) {
      final i = (a + k) % n;
      final d = ((bx - ax) * (ay - pts[i][1]) - (ax - pts[i][0]) * (by - ay)).abs() / L;
      if (d > md) {
        md = d;
        mi = i;
      }
    }
    if (md > eps) {
      keep[mi] = 1;
      stack.add([a, mi]);
      stack.add([mi, b]);
    }
  }
  final out = <int>[];
  for (var i = 0; i < n; i++) {
    if (keep[i] != 0) out.add(i);
  }
  return out;
}
