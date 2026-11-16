import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fitted/engine/colors.dart';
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

  test('stripes, checks and prints are patterned', () {
    expect(check((x, y) => (y ~/ 6).isEven ? [35, 48, 79] : [245, 245, 240]), isTrue);
    expect(check((x, y) => ((x ~/ 10) + (y ~/ 10)).isEven ? [190, 40, 40] : [30, 30, 30]), isTrue);
    final r = math.Random(3);
    final dots = List.generate(400, (_) => [r.nextInt(200), r.nextInt(240)]);
    expect(check((x, y) => dots.any((d) => (d[0] - x).abs() < 3 && (d[1] - y).abs() < 3) ? [250, 220, 60] : [30, 90, 60]), isTrue);
  });
}
