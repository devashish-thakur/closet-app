import 'dart:typed_data';

import 'package:fitted/engine/pipeline.dart' show Garment, joinPairs;
import 'package:flutter_test/flutter_test.dart';

const w = 200, h = 100;

Garment item(int x0, int y0, int x1, int y1, {String label = 'item'}) {
  final m = Uint8List(w * h);
  for (var y = y0; y < y1; y++) {
    m.fillRange(y * w + x0, y * w + x1, 1);
  }
  return Garment(label: label, mask: m, score: 0.5, subject: 1, person: false, notes: []);
}

/// The photo in 8-bit Lab: grey everywhere, [gold] inside the given boxes.
Uint8List lab([List<List<int>> gold = const []]) {
  final out = Uint8List(w * h * 3);
  for (var i = 0; i < w * h; i++) {
    out.setRange(i * 3, i * 3 + 3, [150, 128, 128]);
  }
  for (final b in gold) {
    for (var y = b[1]; y < b[3]; y++) {
      for (var x = b[0]; x < b[2]; x++) {
        out.setRange((y * w + x) * 3, (y * w + x) * 3 + 3, [190, 135, 190]);
      }
    }
  }
  return out;
}

void main() {
  test('two matching objects side by side (a pair of earrings or shoes) become one', () {
    final a = item(20, 10, 60, 90), b = item(110, 12, 152, 90);
    final out = joinPairs([a, b], lab(), w, h);
    expect(out, hasLength(1));
    expect(out.single.mask[50 * w + 30], 1);
    expect(out.single.mask[50 * w + 130], 1);
    expect(out.single.notes.single, contains('pair'));
  });

  test('different objects stay apart: other sizes, colours, too far apart, or not items', () {
    // a bag and a small purse
    expect(joinPairs([item(10, 10, 90, 90), item(120, 40, 150, 70)], lab(), w, h), hasLength(2));
    // the same shape in two colours
    expect(
      joinPairs(
        [item(20, 10, 60, 90), item(110, 10, 150, 90)],
        lab([
          [110, 10, 150, 90],
        ]),
        w,
        h,
      ),
      hasLength(2),
    );
    // far apart (the gap wider than either)
    expect(joinPairs([item(0, 10, 30, 90), item(160, 10, 190, 90)], lab(), w, h), hasLength(2));
    // one above the other
    expect(joinPairs([item(20, 0, 60, 40), item(20, 55, 60, 95)], lab(), w, h), hasLength(2));
    // clothes are never joined
    expect(joinPairs([item(20, 10, 60, 90, label: 'upper'), item(110, 10, 150, 90, label: 'upper')], lab(), w, h), hasLength(2));
  });

  test('three earrings: one pair is joined, the third stays', () {
    final out = joinPairs([item(5, 10, 35, 90), item(60, 10, 90, 90), item(115, 10, 145, 90)], lab(), w, h);
    expect(out, hasLength(2));
  });
}
