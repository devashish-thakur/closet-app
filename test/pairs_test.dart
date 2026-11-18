import 'dart:typed_data';

import 'package:fitted/engine/pipeline.dart' show Garment, isUnreadPerson, joinPairs, wholeObjectNote;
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

  test("a pair's certain-backdrop masks do not wipe out each other's grey or white parts", () {
    final a = item(20, 10, 60, 90), b = item(110, 12, 152, 90);
    // each one's "never" covers everything outside itself that is backdrop- or shadow-coloured,
    // the other's silver drop included; and some real backdrop at the corner
    Uint8List never(Garment self) {
      final m = Uint8List(w * h);
      for (var i = 0; i < w * h; i++) {
        if (self.mask[i] == 0) m[i] = 1;
      }
      return m;
    }

    a.never = never(a);
    b.never = never(b);
    final j = joinPairs([a, b], lab(), w, h).single;
    expect(j.never![50 * w + 30], 0); // a's part
    expect(j.never![50 * w + 130], 0); // b's part
    expect(j.never![2 * w + 2], 1); // the backdrop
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

  test('a person kept whole because no clothes were recognised on them is not an item', () {
    // shoulders, elbows, wrists, hips (x, y pairs) of a person standing in the middle
    const joints = <double>[110, 30, 90, 30, 115, 45, 85, 45, 118, 58, 82, 58, 106, 60, 94, 60, 106, 80, 94, 80, 106, 98, 94, 98];
    Garment whole() => item(70, 10, 130, 100)
      ..notes.add(wholeObjectNote)
      ..bbox = [70, 10, 130, 100];
    expect(isUnreadPerson(whole(), joints), isTrue);
    // a bag beside the person, kept whole: still an item
    final bag = item(150, 40, 190, 90)
      ..notes.add(wholeObjectNote)
      ..bbox = [150, 40, 190, 90];
    expect(isUnreadPerson(bag, joints), isFalse);
    // an object cut from a product shot (not the "whole object" fallback)
    expect(isUnreadPerson(item(70, 10, 130, 100)..bbox = [70, 10, 130, 100], joints), isFalse);
    // a pose the finder imagined on an upright watch: its "ankles" above its "hips"
    const imagined = <double>[110, 30, 90, 30, 115, 50, 85, 50, 118, 70, 82, 70, 106, 70, 94, 70, 106, 50, 94, 50, 106, 45, 94, 45];
    expect(isUnreadPerson(whole(), imagined), isFalse);
  });
}
