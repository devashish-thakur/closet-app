// Colour analysis of a cutout, and the named fashion palette the outfit rules reason with.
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
  // merge clusters that got the same name
  final merged = <ColourInfo>[];
  for (final c in out) {
    final same = merged.where((m) => m.name == c.name);
    if (same.isNotEmpty) {
      same.first.share += c.share;
    } else {
      merged.add(ColourInfo(hex: c.hex, name: c.name, share: c.share, lab: c.lab, neutral: c.neutral));
    }
  }
  return merged;
}
