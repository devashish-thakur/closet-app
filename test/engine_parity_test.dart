// Runs the Dart cutout pipeline on cached model outputs and compares it with the TypeScript
// engine that was verified earlier. Data: tool/dump_parity.ts writes it to $PARITY_DIR.
import 'dart:convert';
import 'dart:io';

import 'package:fitted/engine/engine.dart';
import 'package:fitted/engine/imageops.dart';
import 'package:fitted/engine/pipeline.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Float32List _f32(String p) {
  final b = File(p).readAsBytesSync();
  return b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4);
}

void main() {
  test('background steps run in a real isolate and stream progress', () async {
    final dir = Platform.environment['PARITY_DIR'];
    if (dir == null) return;
    final d = Directory(dir).listSync().whereType<Directory>().firstWhere((x) => x.path.endsWith('polo.png'));
    final meta = jsonDecode(File('${d.path}/meta.json').readAsStringSync()) as Map<String, dynamic>;
    final img = RGBImage(meta['w'] as int, meta['h'] as int, File('${d.path}/rgb.bin').readAsBytesSync());
    final P = List.generate(4, (k) => Float32List.fromList(_f32('${d.path}/P$k.bin')));
    final F = Float32List.fromList(_f32('${d.path}/F.bin'));
    expect((await chwInBackground(img, 768, true)).length, 3 * 768 * 768);
    expect(await zoomInBackground(img, P, F), isA<List<List<int>>>());
    // a progress callback that captures UI-ish state must not be sent to the isolate
    final stages = <String>[];
    final notifier = ValueNotifier<int>(0)..addListener(() {});
    final r = await finishInBackground(img, P, F, (s, f) {
      stages.add(s);
      notifier.value++;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(r.garments.length, 1);
    expect(r.garments.first.png.length, greaterThan(1000));
    expect(stages, containsAll(['Cleaning edges', 'Refining edges', 'Saving cutouts']));
  });

  final dir = Platform.environment['PARITY_DIR'];
  if (dir == null || !Directory(dir).existsSync()) {
    test('parity data missing', () {}, skip: 'set PARITY_DIR to run the engine parity test');
    return;
  }
  for (final d in Directory(dir).listSync().whereType<Directory>()) {
    test('parity ${d.path.split('/').last}', () {
      final meta = jsonDecode(File('${d.path}/meta.json').readAsStringSync()) as Map<String, dynamic>;
      final w = meta['w'] as int, h = meta['h'] as int;
      final img = RGBImage(w, h, File('${d.path}/rgb.bin').readAsBytesSync());
      final P = List.generate(4, (k) => Float32List.fromList(_f32('${d.path}/P$k.bin')));
      final F = Float32List.fromList(_f32('${d.path}/F.bin'));
      final sw = Stopwatch()..start();
      final r = postProcess(img, P, F);
      final ms = sw.elapsedMilliseconds;
      final want = (meta['garments'] as List).cast<Map<String, dynamic>>();
      // ignore: avoid_print
      print(
        '${d.path.split('/').last}: ${r.mode} ${r.garments.map((g) => '${g.label} ${g.bbox} ${g.colours.map((c) => c.name).toList()} ${g.notes}').toList()} ${ms}ms',
      );
      expect(r.mode, meta['mode']);
      expect(r.person, meta['person']);
      expect(r.garments.length, want.length);
      for (var i = 0; i < want.length; i++) {
        final g = r.garments[i];
        expect(g.label, want[i]['label']);
        final wb = (want[i]['bbox'] as List).cast<int>();
        for (var k = 0; k < 4; k++) {
          expect((g.bbox![k] - wb[k]).abs(), lessThanOrEqualTo(3), reason: 'bbox $k');
        }
        // alpha agreement on the same crop
        final ta = _f32('${d.path}/alpha$i.bin');
        final ow = g.bbox![2] - g.bbox![0], tw = wb[2] - wb[0];
        var inter = 0, uni = 0, added = 0;
        for (var y = wb[1]; y < wb[3]; y++) {
          for (var x = wb[0]; x < wb[2]; x++) {
            final a = ta[(y - wb[1]) * tw + (x - wb[0])] > 0.5;
            final bx = x - g.bbox![0], by = y - g.bbox![1];
            final b = bx >= 0 && by >= 0 && bx < ow && by < g.bbox![3] - g.bbox![1] && g.alpha![by * ow + bx] > 0.5;
            if (a && b) inter++;
            if (a || b) uni++;
            if (b && !a) added++;
          }
        }
        final iou = inter / uni;
        // ignore: avoid_print
        print('  garment $i IoU ${iou.toStringAsFixed(4)}');
        if (g.notes.contains('opened the gap between the legs')) {
          // newer than the reference: the backdrop between trouser legs is taken out, nothing added
          expect(iou, greaterThan(0.85));
          expect(added, lessThan(0.002 * uni));
        } else {
          expect(iou, greaterThan(0.99));
        }
        expect(g.colours.first.name, (want[i]['colours'] as List).first);
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
