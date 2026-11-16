// Colour analysis of a cutout, and the named fashion palette the outfit rules reason with.
import 'dart:math' as math;
import 'dart:typed_data';

import 'imageops.dart';

class ColourInfo {
  final String hex;
  final String name;
  double share; // 0..1 of the garment's visible area
  final List<double> lab;
  final bool neutral;
  ColourInfo({required this.hex, required this.name, required this.share, required this.lab, required this.neutral});

  Map<String, dynamic> toJson() => {'hex': hex, 'name': name, 'share': share, 'lab': lab, 'neutral': neutral};
  factory ColourInfo.fromJson(Map<String, dynamic> j) => ColourInfo(
    hex: j['hex'] as String,
    name: j['name'] as String,
    share: (j['share'] as num).toDouble(),
    lab: (j['lab'] as List).map((e) => (e as num).toDouble()).toList(),
    neutral: j['neutral'] as bool? ?? true,
  );
}

class NamedColour {
  final String name, hex;
  final bool neutral;
  const NamedColour(this.name, this.hex, this.neutral);
}

const List<NamedColour> palette = [
  NamedColour('Black', '#1c1c1f', true),
  NamedColour('Charcoal', '#3d3f45', true),
  NamedColour('Grey', '#8c8f96', true),
  NamedColour('Light grey', '#c9cbd0', true),
  NamedColour('White', '#f6f6f4', true),
  NamedColour('Cream', '#efe6d2', true),
  NamedColour('Beige', '#cdbb9c', true),
  NamedColour('Camel', '#b38b5d', true),
  NamedColour('Brown', '#6e4a2f', true),
  NamedColour('Navy', '#23304f', true),
  NamedColour('Denim', '#4c6a92', true),
  NamedColour('Light blue', '#9cc6e4', false),
  NamedColour('Blue', '#2f5fd0', false),
  NamedColour('Teal', '#1f7a7a', false),
  NamedColour('Green', '#2e8b57', false),
  NamedColour('Olive', '#6b7a55', true),
  NamedColour('Mint', '#a8dcc0', false),
  NamedColour('Yellow', '#f2d544', false),
  NamedColour('Mustard', '#c9a227', false),
  NamedColour('Orange', '#f08a24', false),
  NamedColour('Rust', '#b5562f', false),
  NamedColour('Red', '#d1302b', false),
  NamedColour('Burgundy', '#7a1f33', false),
  NamedColour('Pink', '#ec8fb4', false),
  NamedColour('Blush', '#e8b8b0', false),
  NamedColour('Lavender', '#b9a8e0', false),
  NamedColour('Purple', '#5d3a9b', false),
];

List<int> hexToRgb(String hex) {
  final v = int.parse(hex.replaceFirst('#', ''), radix: 16);
  return [(v >> 16) & 255, (v >> 8) & 255, v & 255];
}

String rgbToHex(num r, num g, num b) => '#${[r, g, b].map((v) => clamp8(v).toRadixString(16).padLeft(2, '0')).join()}';

List<double> hexToLab(String hex) {
  final c = hexToRgb(hex);
  return rgbToLab(c[0], c[1], c[2]);
}

final List<List<double>> _paletteLab = palette.map((p) => hexToLab(p.hex)).toList();

NamedColour nameColour(List<double> lab) {
  var best = 0;
  var bd = double.infinity;
  for (var i = 0; i < palette.length; i++) {
    final q = _paletteLab[i];
    // weight lightness a bit less so shading does not flip the name
    final d = 0.7 * (lab[0] - q[0]) * (lab[0] - q[0]) + (lab[1] - q[1]) * (lab[1] - q[1]) + (lab[2] - q[2]) * (lab[2] - q[2]);
    if (d < bd) {
      bd = d;
      best = i;
    }
  }
  return palette[best];
}

/// Dominant colours of a cutout: k-means in Lab over the opaque pixels.
List<ColourInfo> analyseColours(Uint8List rgb, Float32List alpha, [int k = 3]) {
  final pts = <List<double>>[];
  final rgbs = <List<int>>[];
  final n = alpha.length;
  var opaque = 0;
  for (var i = 0; i < n; i++) {
    if (alpha[i] > 0.9) opaque++;
  }
  final step = (opaque / 4000).floor() < 1 ? 1 : (opaque / 4000).floor();
  var seen = 0;
  for (var i = 0; i < n; i++) {
    if (alpha[i] <= 0.9) continue;
    if (seen++ % step != 0) continue;
    final r = rgb[i * 3], g = rgb[i * 3 + 1], b = rgb[i * 3 + 2];
    pts.add(rgbToLab(r, g, b));
    rgbs.add([r, g, b]);
  }
  if (pts.isEmpty) return [];
  final order = List<int>.generate(pts.length, (i) => i)..sort((a, b) => pts[a][0].compareTo(pts[b][0]));
  final kk = k < pts.length ? k : pts.length;
  var cents = List<List<double>>.generate(kk, (j) => List<double>.from(pts[order[((j + 0.5) * pts.length / k).floor()]]));
  final assign = Int32List(pts.length);
  for (var it = 0; it < 12; it++) {
    for (var i = 0; i < pts.length; i++) {
      var bj = 0;
      var bd = double.infinity;
      for (var j = 0; j < cents.length; j++) {
        final a = pts[i][0] - cents[j][0], b = pts[i][1] - cents[j][1], c = pts[i][2] - cents[j][2];
        final d = a * a + b * b + c * c;
        if (d < bd) {
          bd = d;
          bj = j;
        }
      }
      assign[i] = bj;
    }
    cents = List.generate(cents.length, (j) {
      var s0 = 0.0, s1 = 0.0, s2 = 0.0;
      var m = 0;
      for (var i = 0; i < pts.length; i++) {
        if (assign[i] == j) {
          s0 += pts[i][0];
          s1 += pts[i][1];
          s2 += pts[i][2];
          m++;
        }
      }
      return m > 0 ? [s0 / m, s1 / m, s2 / m] : cents[j];
    });
  }
  final out = <ColourInfo>[];
  for (var j = 0; j < cents.length; j++) {
    var r = 0, g = 0, b = 0, m = 0;
    for (var i = 0; i < pts.length; i++) {
      if (assign[i] == j) {
        r += rgbs[i][0];
        g += rgbs[i][1];
        b += rgbs[i][2];
        m++;
      }
    }
    final named = nameColour(cents[j]);
    final share = m / pts.length;
    if (share <= 0.06) continue;
    out.add(ColourInfo(hex: m > 0 ? rgbToHex(r / m, g / m, b / m) : '#888888', name: named.name, share: share, lab: cents[j], neutral: named.neutral));
  }
  out.sort((a, b) => b.share.compareTo(a.share));
  // merge clusters that got the same name, or are only light and shadow on one colour:
  // same hue, mostly a change in lightness (a navy top's folds are not black and denim)
  bool shadeOf(List<double> a, List<double> b) {
    final ca = math.sqrt(a[1] * a[1] + a[2] * a[2]), cb = math.sqrt(b[1] * b[1] + b[2] * b[2]);
    final de = math.sqrt(math.pow(a[0] - b[0], 2) + math.pow(a[1] - b[1], 2) + math.pow(a[2] - b[2], 2));
    if (de < 12) return true;
    if (ca < 8 && cb < 8) return (a[0] - b[0]).abs() < 24; // black and charcoal folds of one dark piece
    if (ca < 6 || cb < 6) return false; // a true grey/black/white next to a colour is its own colour
    var dh = (math.atan2(a[2], a[1]) - math.atan2(b[2], b[1])).abs() * 180 / math.pi;
    if (dh > 180) dh = 360 - dh;
    return dh < 22 && (a[0] - b[0]).abs() < 38 && (ca - cb).abs() < 30;
  }

  final merged = <ColourInfo>[];
  for (final c in out) {
    final same = merged.where((m) => m.name == c.name || shadeOf(m.lab, c.lab));
    if (same.isNotEmpty) {
      same.first.share += c.share;
    } else {
      merged.add(ColourInfo(hex: c.hex, name: c.name, share: c.share, lab: c.lab, neutral: c.neutral));
    }
  }
  return merged;
}

/// Is the garment patterned (stripes, checks, prints) rather than a solid colour?
/// Share of neighbouring opaque pixels, away from the outline, with a sharp colour step.
/// Shading and folds change colour gradually; a pattern changes it abruptly and often.
bool isPatterned(Uint8List rgb, Float32List alpha, int w, int h) => patternScore(rgb, alpha, w, h) > 0.05;

/// Share of sharp colour steps between neighbouring inner pixels (0 for a flat colour).
double patternScore(Uint8List rgb, Float32List alpha, int w, int h) {
  final step = math.max(1, (math.max(w, h) / 220).round());
  final sw = w ~/ step, sh = h ~/ step;
  if (sw < 8 || sh < 8) return 0;
  final lab = List<List<double>?>.filled(sw * sh, null);
  for (var y = 0; y < sh; y++) {
    for (var x = 0; x < sw; x++) {
      final i = (y * step) * w + x * step;
      if (alpha[i] < 0.95) continue;
      lab[y * sw + x] = rgbToLab(rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2]);
    }
  }
  bool inner(int x, int y) {
    // two samples in from the outline in every direction
    for (var d = 1; d <= 2; d++) {
      if (x - d < 0 || y - d < 0 || x + d >= sw || y + d >= sh) return false;
      if (lab[y * sw + x - d] == null || lab[y * sw + x + d] == null || lab[(y - d) * sw + x] == null || lab[(y + d) * sw + x] == null) return false;
    }
    return true;
  }

  var pairs = 0, sharp = 0;
  for (var y = 0; y < sh - 1; y++) {
    for (var x = 0; x < sw - 1; x++) {
      final a = lab[y * sw + x];
      if (a == null || !inner(x, y)) continue;
      for (final b in [lab[y * sw + x + 1], lab[(y + 1) * sw + x]]) {
        if (b == null) continue;
        pairs++;
        final dl = 0.5 * (a[0] - b[0]), da = a[1] - b[1], db = a[2] - b[2]; // shine and shade are mostly lightness
        if (dl * dl + da * da + db * db > 18 * 18) sharp++;
      }
    }
  }
  return pairs > 200 ? sharp / pairs : 0;
}

/// Trousers, shorts or skirt, from the cutout's shape: legs show as two separate runs across the
/// lower part of the garment; a skirt stays one piece. Shorts are legged and not much taller than wide.
/// 'long sleeve' when the top's sleeves reach down beside the body, 'tee' when the body narrows
/// below short sleeves, null when the shape doesn't say (sleeveless, arms crossed…).
/// Long sleeves: most rows in the lower half split into separate runs (sleeve | body | sleeve) and
/// the middle is as wide as the shoulders. Short sleeves: the shoulders are much wider than the body.
String? upperStyle(Float32List alpha, int w, int h) {
  var x0 = w, x1 = -1, y0 = h, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (alpha[y * w + x] > 0.5) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    }
  }
  if (x1 < 0) return null;
  final gh = y1 - y0 + 1, gw = x1 - x0 + 1;
  if (gh < 24 || gw < 24) return null;
  int extent(int y) {
    var l = -1, r = -1;
    for (var x = x0; x <= x1; x++) {
      if (alpha[y * w + x] > 0.5) {
        if (l < 0) l = x;
        r = x;
      }
    }
    return l < 0 ? 0 : r - l + 1;
  }

  var shoulders = 0;
  for (var y = y0 + (gh * 0.15).round(); y < y0 + (gh * 0.35).round(); y++) {
    shoulders = math.max(shoulders, extent(y));
  }
  var midSum = 0, midN = 0;
  for (var y = y0 + (gh * 0.45).round(); y < y0 + (gh * 0.6).round(); y++) {
    final e = extent(y);
    if (e > 0) {
      midSum += e;
      midN++;
    }
  }
  if (shoulders == 0 || midN == 0) return null;
  final ratio = midSum / midN / shoulders;
  final minRun = math.max(2, (gw * 0.04).round());
  var split = 0, rows = 0;
  for (var y = y0 + (gh * 0.55).round(); y < y0 + (gh * 0.9).round(); y++) {
    var runs = 0, len = 0;
    for (var x = x0; x <= x1 + 1; x++) {
      final on = x <= x1 && alpha[y * w + x] > 0.5;
      if (on) {
        len++;
      } else {
        if (len >= minRun) runs++;
        len = 0;
      }
    }
    rows++;
    if (runs >= 2) split++;
  }
  final splitShare = rows == 0 ? 0 : split / rows;
  if (splitShare >= 0.35 && ratio >= 0.9) return 'long sleeve';
  if (splitShare < 0.3 && ratio <= 0.82) return 'tee';
  return null;
}

String lowerStyle(Float32List alpha, int w, int h) {
  var x0 = w, x1 = -1, y0 = h, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (alpha[y * w + x] > 0.5) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    }
  }
  if (x1 < 0) return 'trousers';
  final gh = y1 - y0 + 1, gw = x1 - x0 + 1;
  var legged = 0, rows = 0;
  final minRun = math.max(2, (gw * 0.08).round());
  for (var y = y0 + (gh * 0.7).round(); y <= y1 - (gh * 0.04).round(); y++) {
    var runs = 0, len = 0;
    for (var x = x0; x <= x1 + 1; x++) {
      final on = x <= x1 && alpha[y * w + x] > 0.5;
      if (on) {
        len++;
      } else {
        if (len >= minRun) runs++;
        len = 0;
      }
    }
    rows++;
    if (runs >= 2) legged++;
  }
  final legs = rows > 0 && legged > 0.5 * rows;
  if (!legs) return 'skirt';
  return gh < 1.15 * gw ? 'shorts' : 'trousers';
}
