import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fitted/models.dart';
import 'package:fitted/tryon/compose.dart';
import 'package:fitted/tryon/fit.dart';
import 'package:fitted/tryon/straight.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tee laid flat (body and two sleeves), turned by [angle] radians about its middle, in a
/// 300x300 cutout; [fold] leaves its right sleeve folded under.
GarmentMask tee({double angle = 0, bool fold = false}) {
  const w = 300, h = 300;
  final a = Uint8List(w * h);
  bool inTee(double x, double y) {
    final body = x >= 100 && x < 200 && y >= 60 && y < 260;
    final left = x >= 40 && x < 100 && y >= 60 && y < 120;
    final right = !fold && x >= 200 && x < 260 && y >= 60 && y < 120;
    return body || left || right;
  }

  final c = math.cos(-angle), s = math.sin(-angle);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final dx = x - 150.0, dy = y - 150.0;
      if (inTee(150 + c * dx - s * dy, 150 + s * dx + c * dy)) a[y * w + x] = 1;
    }
  }
  return GarmentMask(w, h, a);
}

/// Someone standing straight, facing the camera (x, y: shoulders, elbows, wrists, hips, knees,
/// ankles; the person's left on the photo's right).
List<V2> standing() => jointsFromList(const <double>[370, 300, 230, 300, 395, 440, 205, 440, 410, 570, 190, 570, 345, 580, 255, 580, 350, 800, 250, 800, 352, 1010, 248, 1010]);

void main() {
  final m = tee();

  test('a garment laid flat, straight, can be tried on; turned, folded, it cannot', () {
    expect(flatSymmetry(m), greaterThan(0.95));
    expect(straightIssue(m, kindTop, null), isNull);
    expect(straightIssue(tee(angle: 0.35), kindTop, null), contains('not photographed straight'));
    expect(straightIssue(tee(fold: true), kindTop, null), contains('not photographed straight'));
  });

  test('shoes, bags and jewellery are placed whole: any photo of them will do', () {
    expect(straightIssue(tee(fold: true), kindShoes, null), isNull);
    expect(straightIssue(tee(fold: true), kindBag, null), isNull);
    expect(straightIssue(tee(fold: true), kindJewel, null), isNull);
  });

  test('worn: straight when the person stands straight, facing the camera', () {
    expect(straightIssue(m, kindTop, standing()), isNull);
    expect(straightIssue(m, kindBottom, standing()), isNull);
    expect(straightIssue(m, kindTop, standing(), full: true), isNull);
  });

  test('worn: turned, from the back, leaning, arms across, sitting or legs crossed is not straight', () {
    List<V2> change(void Function(List<V2> j) f) => standing()..let(f);
    expect(straightIssue(m, kindTop, change((j) => j[jLS] = V2(j[jRS].x + 40, j[jLS].y))), contains('turned to the side'));
    expect(
      straightIssue(
        m,
        kindTop,
        change((j) {
          final l = j[jLS];
          j[jLS] = j[jRS];
          j[jRS] = l;
        }),
      ),
      contains('back to the camera'),
    );
    expect(
      straightIssue(
        m,
        kindTop,
        change((j) {
          for (final k in [jLS, jRS]) {
            j[k] = V2(j[k].x + 70, j[k].y);
          }
        }),
      ),
      contains('leaning'),
    );
    // hands clasped in front of the top
    expect(
      straightIssue(
        m,
        kindTop,
        change((j) {
          j[jLW] = const V2(310, 520);
          j[jRW] = const V2(290, 520);
        }),
      ),
      contains('cross in front'),
    );
    // (arms across do not matter for trousers)
    expect(
      straightIssue(
        m,
        kindBottom,
        change((j) {
          j[jLW] = const V2(310, 520);
          j[jRW] = const V2(290, 520);
        }),
      ),
      isNull,
    );
    // sitting: knees out in front
    expect(straightIssue(m, kindBottom, change((j) => j[jLK] = V2(j[jLK].x + 150, j[jLK].y - 120))), contains('sitting or bending'));
    expect(
      straightIssue(
        m,
        kindBottom,
        change((j) {
          final a = j[jLA];
          j[jLA] = j[jRA];
          j[jRA] = a;
        }),
      ),
      contains('crossed'),
    );
    // a dress is worn on the legs too
    expect(straightIssue(m, kindTop, change((j) => j[jLK] = V2(j[jLK].x + 150, j[jLK].y - 120)), full: true), contains('sitting or bending'));
  });

  test('the verdict is kept for each way a garment could be worn, and follows its category', () {
    // worn, with the arms across the front: not straight as a top, fine as trousers
    final j = standing()
      ..[jLW] = const V2(310, 520)
      ..[jRW] = const V2(290, 520);
    final issues = straightIssues(m, j);
    expect(issues['top'], contains('cross in front'));
    expect(issues.containsKey('bottom'), isFalse);
    final it = Item(id: 'a', createdAt: 1, name: 'Tee', category: Category.top, colours: [], straightIssues: issues);
    expect(it.notStraight, contains('cross in front'));
    it.category = Category.bottom; // (the person says it is trousers)
    expect(it.notStraight, isNull);
    it.category = Category.accessory; // (or a scarf: not fitted, so not checked)
    expect(it.notStraight, isNull);
    // kept, and read back; the first version's single verdict is read as its category's
    expect(Item.fromJson(it.toJson()).straightIssues, issues);
    final old = Item.fromJson({'id': 'b', 'createdAt': 1, 'name': 'Jeans', 'category': 'bottom', 'colours': [], 'notStraight': 'folded'});
    expect(old.notStraight, 'folded');
  });

  test('trousers photographed from the waist down: only the legs are looked at', () {
    // the shoulders are the pose finder's guesses outside the picture (here: swapped)
    final j = standing();
    final l = j[jLS];
    j[jLS] = j[jRS];
    j[jRS] = l;
    final issues = straightIssues(m, j);
    expect(issues['top'], isNotNull);
    expect(issues['bottom'], isNull);
  });

  test('trousers laid on their side or upside down are not straight', () {
    // trousers: a waist band and two legs, 120 wide, 200 tall
    GarmentMask trousers({bool side = false, bool flip = false}) {
      const w = 260, h = 260;
      final a = Uint8List(w * h);
      bool inT(int x, int y) => (y >= 30 && y < 80 && x >= 70 && x < 190) || (y >= 80 && y < 230 && ((x >= 70 && x < 125) || (x >= 135 && x < 190)));
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final (sx, sy) = side ? (y, w - 1 - x) : (x, flip ? h - 1 - y : y);
          if (inT(sx, sy)) a[y * w + x] = 1;
        }
      }
      return GarmentMask(w, h, a);
    }

    expect(straightIssues(trousers(), null)['bottom'], isNull);
    expect(straightIssues(trousers(side: true), null)['bottom'], contains('on its side or upside down'));
    expect(straightIssues(trousers(flip: true), null)['bottom'], contains('on its side or upside down'));
  });

  test('a folded top, or one with its sleeves tucked behind, is not straight; a cami is', () {
    GarmentMask draw(bool Function(int x, int y) inside) {
      const w = 300, h = 320;
      final a = Uint8List(w * h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (inside(x, y)) a[y * w + x] = 1;
        }
      }
      return GarmentMask(w, h, a);
    }

    // a shirt folded as shops stack them: a block with its collar on top
    final folded = draw((x, y) => (y >= 50 && y < 300 && x >= 40 && x < 260) || (y >= 25 && y < 50 && x >= 110 && x < 190));
    expect(flatSymmetry(folded), greaterThan(0.95)); // (the same on both sides)
    final issues = straightIssues(folded, null);
    expect(straightIssueFor(issues, Category.top), contains('folded'));
    expect(straightIssueFor(issues, Category.outer), contains('folded'));
    expect(straightIssue(folded, kindTop, null), contains('folded'));
    // a pencil skirt or a sheath dress is such a block too
    expect(straightIssueFor(issues, Category.bottom), isNull);
    expect(straightIssueFor(issues, Category.dress), isNull);
    // so is a strapless tube top: its style tells them apart
    expect(straightIssueFor(issues, Category.top, 'tube top'), isNull);
    expect(straightIssue(folded, kindTop, null, style: 'Bandeau'), isNull);
    final it = Item(id: 't', createdAt: 1, name: 'Yellow top', category: Category.top, colours: [], straightIssues: issues);
    expect(it.notStraight, contains('folded'));
    it.style = 'tube top';
    expect(it.notStraight, isNull);
    // a jacket is never strapless; and a folded verdict kept by an older version (under 'top')
    // is read as one
    expect(straightIssueFor(issues, Category.outer, 'tube top'), contains('folded'));
    final old = Item.fromJson({'id': 'o', 'createdAt': 1, 'name': 'Top', 'category': 'top', 'style': 'tube top', 'colours': [], 'straight': {'top': 'it looks folded, or its sleeves are tucked in'}});
    expect(old.straightIssues!.containsKey('folded'), isTrue);
    expect(old.notStraight, isNull);
    // (one at an angle is not straight whatever its style)
    expect(straightIssueFor(straightIssues(tee(angle: 0.35), null), Category.top, 'tube top'), contains('not photographed straight'));
    // the tee laid out with its sleeves; a cami (straps above its body)
    expect(straightIssues(m, null), isEmpty);
    final cami = draw((x, y) => (y >= 120 && y < 300 && x >= 100 && x < 200) || (y >= 60 && y < 120 && ((x >= 105 && x < 115) || (x >= 185 && x < 195))));
    expect(straightIssue(cami, kindTop, null), isNull);
    // a sleeveless shell top (small armholes, high neck) fills its box as much as a folded one,
    // but its armholes cut into its sides
    final shell = draw((x, y) {
      final u = (x - 50) / 200, v = (y - 20) / 260;
      if (u < 0 || u >= 1 || v < 0 || v >= 1) return false;
      final arm = v < 0.28 ? 0.12 * (1 - (v / 0.28) * (v / 0.28)) : 0.0;
      final neck = v < 0.08 ? 0.15 * (1 - (v / 0.08) * (v / 0.08)) : 0.0;
      return math.min(u, 1 - u) >= arm && (u - 0.5).abs() >= neck;
    });
    expect(straightIssue(shell, kindTop, null), isNull);
    // cap sleeves, only a little past the body
    final caps = draw((x, y) => ((x >= 60 && x < 240 && y >= 30 && y < 280) || (y >= 30 && y < 67 && ((x >= 51 && x < 60) || (x >= 240 && x < 249)))) && !(y < 45 && (x - 150).abs() < 30));
    expect(straightIssue(caps, kindTop, null), isNull);
    // a long-sleeve shirt on a hanger, its sleeves hanging against its sides down to above the
    // hem: below the cuffs the body shows alone, so the sleeves are told apart (and fitted)
    bool hanger(int x, int y, {int cuff = 258}) {
      final body = x >= 90 && x < 210 && y >= 20 && y < 300;
      final sleeves = y >= 30 && y < cuff && ((x >= 60 && x < 90) || (x >= 210 && x < 240));
      final slope = y < 50 && ((x < 90 && y < 30 + (90 - x) * 0.6) || (x >= 210 && y < 30 + (x - 210) * 0.6));
      return (body || sleeves) && !slope && !(y < 35 && (x - 150).abs() < 25);
    }

    expect(straightIssue(draw(hanger), kindTop, null), isNull);
    // sleeves right down to the hem: no telling them from the body
    expect(straightIssue(draw((x, y) => hanger(x, y, cuff: 300)), kindTop, null), contains('folded'));
    // a speck of background left beside the folded one does not hide it
    final speck = draw((x, y) => (y >= 50 && y < 300 && x >= 40 && x < 260) || (y >= 25 && y < 50 && x >= 110 && x < 190) || (x >= 290 && x < 293 && y >= 150 && y < 153));
    expect(straightIssue(speck, kindTop, null), contains('folded'));
    // worn, it is fitted from the person's joints: not looked at this way
    expect(straightIssue(folded, kindTop, standing()), isNull);
  });
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
