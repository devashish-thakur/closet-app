import 'dart:math' as math;
import 'dart:typed_data';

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
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
