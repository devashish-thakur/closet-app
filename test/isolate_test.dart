// The cutout steps that run in a background isolate on the phone, run here in a real isolate on
// synthetic model outputs (a "product shot" of a navy top on a white backdrop).
import 'dart:typed_data';

import 'package:fitted/engine/engine.dart';
import 'package:fitted/engine/imageops.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('post-processing and encoding in an isolate, with progress', () async {
    const w = 240, h = 300;
    final rgb = Uint8List(w * h * 3)..fillRange(0, w * h * 3, 245);
    final P = List.generate(4, (_) => Float32List(w * h));
    final F = Float32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        final inside = x > 50 && x < 190 && y > 40 && y < 260;
        if (inside) {
          rgb.setRange(i * 3, i * 3 + 3, [35, 48, 79]);
          P[1][i] = 0.95;
          P[0][i] = 0.05;
          F[i] = 0.98;
        } else {
          P[0][i] = 0.98;
          P[1][i] = 0.02;
        }
      }
    }
    final img = RGBImage(w, h, rgb);
    expect((await chwInBackground(img, 768, true)).length, 3 * 768 * 768);
    final stages = <String>[];
    final ui = ValueNotifier<int>(0)..addListener(() {});
    final r = await finishInBackground(img, P, F, (s, f) {
      stages.add(s);
      ui.value++;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(r.mode, 'product');
    expect(r.garments, hasLength(1));
    expect(r.garments.first.label, 'upper');
    expect(r.garments.first.colours.first.name, 'Navy');
    expect(r.garments.first.patterned, isFalse);
    expect(r.garments.first.png.sublist(1, 4), [80, 78, 71]); // "PNG"
    expect(stages, containsAll(['Cleaning edges', 'Refining edges', 'Saving cutouts']));
  });
}
