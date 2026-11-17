// Cuts garments out of photos whose model outputs are saved (parity data), and writes them over a
// checkerboard, for looking at (not part of the test suite).
//   TRYON_DATA=<scratch dir> PHOTOS=a.jpg,b.jpg flutter test tool/render/engine_cut_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/engine/imageops.dart';
import 'package:fitted/engine/pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

Float32List _f32(String p) {
  final b = File(p).readAsBytesSync();
  return b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4);
}

void main() {
  final dir = Platform.environment['TRYON_DATA'];
  if (dir == null) return;
  test('cut', () {
    for (final name in (Platform.environment['PHOTOS'] ?? '051988_1.jpg').split(',')) {
      final d = '$dir/parity/$name';
      final meta = jsonDecode(File('$d/meta.json').readAsStringSync()) as Map<String, dynamic>;
      final w = meta['w'] as int, h = meta['h'] as int;
      final img = RGBImage(w, h, File('$d/rgb.bin').readAsBytesSync());
      final P = List.generate(4, (k) => Float32List.fromList(_f32('$d/P$k.bin')));
      final r = postProcess(img, P, Float32List.fromList(_f32('$d/F.bin')));
      for (final (gi, g) in r.garments.indexed) {
        final b = g.bbox!;
        final bw = b[2] - b[0], bh = b[3] - b[1];
        final out = im.Image(width: bw, height: bh);
        for (var y = 0; y < bh; y++) {
          for (var x = 0; x < bw; x++) {
            final a = g.alpha![y * bw + x];
            final bg = ((x ~/ 10 + y ~/ 10) % 2 == 0) ? 235 : 180;
            final i = (y * bw + x) * 3;
            out.setPixelRgb(x, y, (g.rgb![i] * a + bg * (1 - a)).round(), (g.rgb![i + 1] * a + bg * (1 - a)).round(), (g.rgb![i + 2] * a + bg * (1 - a)).round());
          }
        }
        File('$dir/render/cut_${name}_$gi.png').writeAsBytesSync(im.encodePng(out));
        // ignore: avoid_print
        print('$name ${g.label} ${g.notes}');
      }
    }
  });
}
