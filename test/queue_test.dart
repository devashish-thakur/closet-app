import 'dart:typed_data';

import 'package:fitted/engine/colors.dart';
import 'package:fitted/engine/engine.dart';
import 'package:fitted/screens/import.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'logic_test.dart' show MemStorage;

void main() {
  test('found pieces survive a restart until they are reviewed', () async {
    cutoutProcessor = (bytes, {onProgress}) async {
      final c = ColourInfo(hex: '#23304f', name: 'Navy', share: 1, lab: hexToLab('#23304f'), neutral: true);
      return CutoutResult(
        'worn',
        true,
        [
          CutoutGarment('upper', Uint8List.fromList([1, 2, 3]), Uint8List.fromList([4, 5]), 10, 12, [c], []),
          CutoutGarment('lower', Uint8List.fromList([6, 7]), Uint8List.fromList([8]), 10, 12, [c], [], style: 'skirt'),
        ],
        [],
        Uint8List(0),
        {},
      );
    };
    final mem = MemStorage();
    final s = AppStore(storage: mem);
    await s.load();
    final q = CutoutQueue();
    await q.attach(s);
    q.add([Uint8List(4)]);
    while (q.found.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    q.found.last.name = 'My skirt';
    q.persist();
    await s.flush();

    // the app restarts
    final s2 = AppStore(storage: mem);
    await s2.load();
    final q2 = CutoutQueue();
    await q2.attach(s2);
    expect(q2.found.map((f) => f.name), ['Navy top', 'My skirt']);
    expect(q2.found.last.g.style, 'skirt');
    expect(q2.found.first.g.png, [1, 2, 3]);

    q2.found.first.include = false;
    final n = await q2.save(s2, 'photo');
    expect(n, 1);
    expect(s2.items.single.name, 'My skirt');
    expect(await s2.blob(s2.items.single.image!), [6, 7]);
    q2.clear();
    expect(s2.settings['pendingImports'], isNull);
    expect(mem.blobs.length, 2); // the skirt's two images; the unticked top's were removed
  });

  test('photos are released once cut out; failed ones can be retried', () async {
    var calls = 0;
    cutoutProcessor = (bytes, {onProgress}) async {
      calls++;
      if (calls == 1) throw Exception('Failed to decode image');
      final c = ColourInfo(hex: '#23304f', name: 'Navy', share: 1, lab: hexToLab('#23304f'), neutral: true);
      return CutoutResult(
        'worn',
        true,
        [
          CutoutGarment('upper', Uint8List.fromList([1]), Uint8List.fromList([2]), 4, 4, [c], []),
        ],
        [],
        Uint8List.fromList([9]),
        {},
      );
    };
    final q = CutoutQueue();
    q.add([Uint8List(10)]);
    while (q.busy || q.jobs.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(q.jobs.single.status, 'error');
    expect(q.jobs.single.message, contains('could not be opened'));
    expect(q.jobs.single.bytes, isNotNull);
    q.retryFailed();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    while (q.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(q.jobs.single.status, 'done');
    expect(q.jobs.single.bytes, isNull);
    expect(q.found, hasLength(1));
  });
}
