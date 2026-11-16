import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fitted/engine/colors.dart';
import 'package:fitted/engine/pipeline.dart' show hasLegs;
import 'package:flutter_test/flutter_test.dart';

/// A 200x240 "garment" (ellipse) filled by [paint].
(Uint8List, Float32List) garment(List<int> Function(int x, int y) paint) {
  const w = 200, h = 240;
  final rgb = Uint8List(w * h * 3), alpha = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final dx = (x - 100) / 95, dy = (y - 120) / 115;
      if (dx * dx + dy * dy > 1) continue;
      final c = paint(x, y);
      final i = y * w + x;
      rgb.setRange(i * 3, i * 3 + 3, c);
      alpha[i] = 1;
    }
  }
  return (rgb, alpha);
}

void main() {
  bool check(List<int> Function(int, int) p) {
    final (rgb, a) = garment(p);
    return isPatterned(rgb, a, 200, 240);
  }

  test('solid, shaded and logo garments are solid', () {
    expect(check((x, y) => [35, 48, 79]), isFalse);
    // folds: smooth shading across the garment
    expect(
      check((x, y) {
        final k = 0.75 + 0.25 * math.sin(x / 14) * math.cos(y / 20);
        return [(35 * k).round(), (48 * k).round(), (79 * k).round()];
      }),
      isFalse,
    );
    // a chest logo
    expect(check((x, y) => (x > 110 && x < 140 && y > 60 && y < 85) ? [240, 240, 240] : [20, 20, 22]), isFalse);
  });

  test('lower garments: trousers, shorts, skirt from the shape', () {
    // trousers: waist band, then two legs down to the hem
    var (a, w, h) = shape((x, y) => y < 60 ? (x > 20 && x < 100) : ((x > 20 && x < 55) || (x > 65 && x < 100)));
    expect(lowerStyle(a, w, h), 'trousers');
    // skirt: an A-line trapezoid, one piece
    (a, w, h) = shape((x, y) => y > 20 && y < 150 && (x - 60).abs() < 25 + (y - 20) * 0.25);
    expect(lowerStyle(a, w, h), 'skirt');
    // shorts: wide and short, with legs
    (a, w, h) = shape((x, y) => y > 40 && y < 140 && (y < 90 ? (x > 5 && x < 115) : ((x > 5 && x < 52) || (x > 68 && x < 115))));
    expect(lowerStyle(a, w, h), 'shorts');
  });

  test('legs vs sleeves (product-shot relabelling)', () {
    Uint8List m(bool Function(int x, int y) on) {
      final out = Uint8List(120 * 200);
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 120; x++) {
          if (on(x, y)) out[y * 120 + x] = 1;
        }
      }
      return out;
    }

    final trousers = m((x, y) => y > 10 && (y < 70 ? (x > 20 && x < 100) : ((x > 22 && x < 56) || (x > 64 && x < 98))));
    expect(hasLegs(trousers, 120, 200), isTrue);
    // long-sleeved top: body ends at 60%, sleeves hang down at the far edges
    final top = m((x, y) => y > 10 && ((x > 30 && x < 90 && y < 120) || (x > 4 && x < 26) || (x > 94 && x < 116)));
    expect(hasLegs(top, 120, 200), isFalse);
    final dress = m((x, y) => y > 10 && (x - 60).abs() < 20 + y * 0.18);
    expect(hasLegs(dress, 120, 200), isFalse);
  });

  test('stripes, checks and prints are patterned', () {
    expect(check((x, y) => (y ~/ 6).isEven ? [35, 48, 79] : [245, 245, 240]), isTrue);
    expect(check((x, y) => ((x ~/ 10) + (y ~/ 10)).isEven ? [190, 40, 40] : [30, 30, 30]), isTrue);
    final r = math.Random(3);
    final dots = List.generate(400, (_) => [r.nextInt(200), r.nextInt(240)]);
    expect(check((x, y) => dots.any((d) => (d[0] - x).abs() < 3 && (d[1] - y).abs() < 3) ? [250, 220, 60] : [30, 90, 60]), isTrue);
  });

  test('light and shadow on one colour make one colour; two colours stay two', () {
    // a navy piece lit from the left: bright, mid and deep shadow bands
    final (rgb, a) = garment((x, y) {
      final f = 0.45 + 0.9 * (1 - x / 200);
      return [(35 * f).round().clamp(0, 255), (48 * f).round().clamp(0, 255), (79 * f).round().clamp(0, 255)];
    });
    final cols = analyseColours(rgb, a);
    expect(cols.map((c) => c.name).toList(), ['Navy']);
    // navy and white halves
    final (rgb2, a2) = garment((x, y) => x < 100 ? [35, 48, 79] : [245, 245, 242]);
    expect(analyseColours(rgb2, a2).map((c) => c.name).toSet(), {'Navy', 'White'});
    // a black piece with charcoal folds
    final (rgb3, a3) = garment((x, y) => (y ~/ 30).isEven ? [22, 22, 24] : [58, 58, 62]);
    expect(analyseColours(rgb3, a3).length, 1);
  });

  test('long sleeves, short sleeves, and no call when unsure', () {
    String? style(bool Function(int x, int y) on) {
      final (a, w, h) = shape(on);
      return upperStyle(a, w, h);
    }

    // sleeves hang down beside the body to the hem
    expect(style((x, y) => y > 10 && ((x > 30 && x < 90) || ((x > 4 && x < 26) || (x > 94 && x < 116)) || (y < 50 && x > 4 && x < 116))), 'long sleeve');
    // short sleeves: wide at the shoulders, the body below is narrow
    expect(style((x, y) => y > 10 && ((x > 30 && x < 90) || (y < 70 && x > 4 && x < 116))), 'tee');
    // a plain column (sleeveless): no call
    expect(style((x, y) => y > 10 && x > 30 && x < 90), isNull);
  });
}

(Float32List, int, int) shape(bool Function(int x, int y) on) {
  const w = 120, h = 200;
  final a = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (on(x, y)) a[y * w + x] = 1;
    }
  }
  return (a, w, h);
}
