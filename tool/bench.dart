// Release-mode (AOT) timing of the cutout post-processing on recorded model outputs.
// dart compile exe tool/bench.dart -o /tmp/bench && /tmp/bench $PARITY_DIR
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';

import 'package:fitted/engine/imageops.dart';
import 'package:fitted/engine/pipeline.dart';

Float32List f32(String p) {
  final b = File(p).readAsBytesSync();
  return Float32List.fromList(b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4));
}

void main(List<String> args) {
  for (final d in Directory(args[0]).listSync().whereType<Directory>()) {
    final meta = jsonDecode(File('${d.path}/meta.json').readAsStringSync());
    final img = RGBImage(meta['w'], meta['h'], File('${d.path}/rgb.bin').readAsBytesSync());
    final P = List.generate(4, (k) => f32('${d.path}/P$k.bin'));
    final F = f32('${d.path}/F.bin');
    final sw = Stopwatch()..start();
    final r = postProcess(img, P, F);
    print('${d.path.split('/').last.padRight(14)} ${sw.elapsedMilliseconds} ms  ${r.timings}');
  }
}
