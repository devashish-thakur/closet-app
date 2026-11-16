// The cutout pipeline on two recorded photos kept in the repo (model outputs quantized to 8 bits),
// so engine regressions show up in CI without the models.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/engine/imageops.dart';
import 'package:fitted/engine/pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

void main() {
  for (final name in ['polo', '051517_1']) {
    test('fixture $name', () {
      final dir = 'test/fixtures/$name';
      final meta = jsonDecode(File('$dir/meta.json').readAsStringSync()) as Map<String, dynamic>;
      final w = meta['w'] as int, h = meta['h'] as int;
      final png = im.decodePng(File('$dir/rgb.png').readAsBytesSync())!;
      final rgb = Uint8List.fromList(png.convert(numChannels: 3).getBytes(order: im.ChannelOrder.rgb));
      final q = gzip.decode(File('$dir/planes.bin.gz').readAsBytesSync());
      Float32List plane(int k) => Float32List.fromList([for (var i = 0; i < w * h; i++) q[k * w * h + i] / 255]);
      final r = postProcess(RGBImage(w, h, rgb), [plane(0), plane(1), plane(2), plane(3)], plane(4));
      expect(r.mode, meta['mode']);
      expect(r.garments.map((g) => g.label).toList(), meta['labels']);
      for (var i = 0; i < r.garments.length; i++) {
        final want = (meta['bbox'] as List)[i] as List;
        for (var k = 0; k < 4; k++) {
          expect((r.garments[i].bbox![k] - (want[k] as int)).abs(), lessThanOrEqualTo(6));
        }
        expect(r.garments[i].colours.first.name, (meta['colour'] as List)[i]);
      }
    });
  }
}
