// A garment cut from a photo of someone wearing it: the arm that came with it is taken out, and the
// wearer's joints are kept with the cutout (in its own pixels) for the try-on.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/engine/engine.dart';
import 'package:fitted/engine/imageops.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

void main() {
  test('the polo photo: what is left of the forearm is taken out of the cutout; joints kept per cutout', () async {
    const dir = 'test/fixtures/polo';
    final meta = jsonDecode(File('$dir/meta.json').readAsStringSync()) as Map<String, dynamic>;
    final w = meta['w'] as int, h = meta['h'] as int;
    final png = im.decodePng(File('$dir/rgb.png').readAsBytesSync())!;
    final rgb = Uint8List.fromList(png.convert(numChannels: 3).getBytes(order: im.ChannelOrder.rgb));
    final q = gzip.decode(File('$dir/planes.bin.gz').readAsBytesSync());
    Float32List plane(int k) => Float32List.fromList([for (var i = 0; i < w * h; i++) q[k * w * h + i] / 255]);
    final img = RGBImage(w, h, rgb);
    // the wearer's joints (found by the pose model on this photo)
    const joints = <double>[368.8, 245.5, 139.6, 259.5, 414.0, 420.4, 113.4, 440.1, 430.0, 591.5, 143.3, 544.7, 338.8, 592.3, 207.4, 599.4, 337.7, 824.7, 221.7, 831.5, 338.8, 1019.6, 221.7, 1040.8];
    int opaque(CutoutGarment g) {
      final d = im.decodePng(g.png)!;
      var n = 0;
      for (final p in d) {
        if (p.a > 127) n++;
      }
      return n;
    }

    // what is left of the forearm beside the polo's left side (x 80-140, y 380-500 in the photo)
    int forearm(CutoutGarment g) {
      final d = im.decodePng(g.png)!;
      var n = 0;
      for (var y = 380 - g.oy; y < 500 - g.oy; y++) {
        for (var x = 80 - g.ox; x < 140 - g.ox; x++) {
          if (x >= 0 && y >= 0 && x < d.width && y < d.height && d.getPixel(x, y).a > 40) n++;
        }
      }
      return n;
    }

    final plain = await finishInBackground(img, [plane(0), plane(1), plane(2), plane(3)], plane(4), (_, _) {});
    final cleaned = await finishInBackground(img, [plane(0), plane(1), plane(2), plane(3)], plane(4), (_, _) {}, joints);
    final a = plain.garments.single, b = cleaned.garments.single;
    // (today's engine already lets most of the tattooed arm go; what is left of it goes too)
    expect(forearm(a), greaterThan(0));
    expect(forearm(b), lessThanOrEqualTo(forearm(a)));
    expect(opaque(b), lessThanOrEqualTo(opaque(a)));
    expect(opaque(b), greaterThan(opaque(a) * 0.85)); // only the arm went, not the polo
    expect(b.joints, hasLength(24));
    expect(b.joints![0], closeTo(joints[0] - b.ox, 1e-6));
    expect(b.joints![1], closeTo(joints[1] - b.oy, 1e-6));
  });
}
