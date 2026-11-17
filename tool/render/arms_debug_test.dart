// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/tryon/compose.dart';
import 'package:fitted/tryon/fit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

Float32List _f32(String p) {
  final b = File(p).readAsBytesSync();
  return b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4);
}

void main() {
  final dir = Platform.environment['TRYON_DATA'];
  if (dir == null) return;
  test('arms', () {
    final wearers = jsonDecode(File('$dir/parity/wearers.json').readAsStringSync()) as Map<String, dynamic>;
    for (final photo in ['polo.png', 'sam1__1_.jpg', 'Jensen.jpeg', '01008_00.jpg', 'model_2.png']) {
      final d = '$dir/parity/$photo';
      final meta = jsonDecode(File('$d/meta.json').readAsStringSync()) as Map<String, dynamic>;
      final w = meta['w'] as int;
      final bbox = ((meta['garments'] as List)[0]['bbox'] as List).cast<int>();
      final bw = bbox[2] - bbox[0], bh = bbox[3] - bbox[1];
      final rgb = File('$d/rgb.bin').readAsBytesSync(), a = _f32('$d/alpha0.bin');
      final rgba = Uint8List(bw * bh * 4);
      for (var y = 0; y < bh; y++) {
        for (var x = 0; x < bw; x++) {
          final s = ((y + bbox[1]) * w + x + bbox[0]) * 3, o = (y * bw + x) * 4;
          rgba.setRange(o, o + 3, rgb, s);
          rgba[o + 3] = (a[y * bw + x] * 255).round().clamp(0, 255);
        }
      }
      final j = (wearers[photo]['joints'] as List).cast<num>();
      final wearer = [for (var k = 0; k < j.length; k += 2) V2(j[k] - bbox[0].toDouble(), j[k + 1] - bbox[1].toDouble())];
      final before = Uint8List.fromList(rgba);
      final n = clearWornArms(rgba, bw, bh, wearer, debug: (m) => print('$photo: $m'));
      print('$photo cleared $n');
      final img = im.Image(width: bw * 2, height: bh, numChannels: 4);
      for (var y = 0; y < bh; y++) {
        for (var x = 0; x < bw; x++) {
          final o = (y * bw + x) * 4;
          final bg = ((x ~/ 10 + y ~/ 10) % 2 == 0) ? 235 : 200;
          int mix(int v, int a) => ((v * a + bg * (255 - a)) / 255).round();
          img.setPixelRgba(x, y, mix(before[o], before[o + 3]), mix(before[o + 1], before[o + 3]), mix(before[o + 2], before[o + 3]), 255);
          img.setPixelRgba(x + bw, y, mix(rgba[o], rgba[o + 3]), mix(rgba[o + 1], rgba[o + 3]), mix(rgba[o + 2], rgba[o + 3]), 255);
        }
      }
      for (final p in wearer) {
        im.fillCircle(img, x: p.x.round(), y: p.y.round(), radius: 4, color: im.ColorRgba8(255, 220, 0, 255));
      }
      File('$dir/render/arms_$photo.png').writeAsBytesSync(im.encodePng(img));
    }
  });
}
