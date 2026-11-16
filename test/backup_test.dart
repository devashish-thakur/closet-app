import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/models.dart';
import 'package:fitted/store/app_store.dart';
import 'package:fitted/store/storage_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'logic_test.dart' show item, MemStorage;

void main() {
  test('zip backup on the phone: export, wipe, restore', () async {
    final tmp = await Directory.systemTemp.createTemp('fitted');
    final s = AppStore(
      storage: IoStorage(root: Directory('${tmp.path}/a'), temp: Directory('${tmp.path}/t')..createSync()),
    );
    await s.load();
    final png = await s.putBlob(Uint8List.fromList(List.generate(5000, (i) => i % 251)), 'png');
    s.putItems([item('x', Category.top, 'Navy')..image = png]);
    s.logWear(['x']);
    final (zip, bytes) = await s.exportBackup();
    expect(zip, endsWith('.zip'));
    expect(bytes, isNull);
    // a fresh phone
    final s2 = AppStore(
      storage: IoStorage(root: Directory('${tmp.path}/b'), temp: Directory('${tmp.path}/t')),
    );
    await s2.load();
    await s2.importBackup(path: zip);
    expect(s2.item('x')?.name, 'Navy top');
    expect((await s2.blob(png))!.length, 5000);
    expect(s2.wearCounts['x'], 1);
    await tmp.delete(recursive: true);
  });

  test('restores a backup from the web version (data-URL images, settings list)', () async {
    final tmp = await Directory.systemTemp.createTemp('fitted');
    final s = AppStore(
      storage: IoStorage(root: Directory('${tmp.path}/a'), temp: tmp),
    );
    await s.load();
    final web = {
      'app': 'fitted',
      'version': 1,
      'items': [
        {
          'id': 'w1',
          'createdAt': 1,
          'name': 'Red tee',
          'category': 'top',
          'colours': [
            {
              'hex': '#d1302b',
              'name': 'Red',
              'share': 1,
              'lab': [50, 60, 40],
              'neutral': false,
            },
          ],
          'occasions': [],
          'seasons': [],
          'warmth': 1,
          'image': 'data:image/png;base64,${base64Encode([137, 80, 78, 71, 1, 2, 3])}',
          'source': 'photo',
          'notes': [],
        },
      ],
      'wears': [],
      'outfits': [],
      'plans': [],
      'wishlist': [],
      'settings': [
        {'key': 'name', 'value': 'Asha'},
      ],
    };
    await s.importBackup(bytes: Uint8List.fromList(utf8.encode(jsonEncode(web))));
    final it = s.item('w1')!;
    expect(it.image, endsWith('.png'));
    expect(await s.blob(it.image!), [137, 80, 78, 71, 1, 2, 3]);
    expect(s.name, 'Asha');
    await tmp.delete(recursive: true);
  });

  test('many overlapping saves always leave a readable closet', () async {
    final tmp = await Directory.systemTemp.createTemp('fitted');
    final s = AppStore(
      storage: IoStorage(root: Directory('${tmp.path}/a'), temp: tmp),
    );
    await s.load();
    final writes = <Future<void>>[];
    for (var i = 0; i < 40; i++) {
      s.putItems([item('x$i', Category.top, 'Navy')]);
      writes.add(s.flush());
    }
    await Future.wait(writes);
    final again = AppStore(
      storage: IoStorage(root: Directory('${tmp.path}/a'), temp: tmp),
    );
    await again.load();
    expect(again.items.length, 40);
    await tmp.delete(recursive: true);
  });

  test('an unreadable closet file is kept aside, never silently replaced', () async {
    final mem = MemStorage()..db = '{"items": [broken';
    final s = AppStore(storage: mem);
    await s.load();
    expect(s.items, isEmpty);
    expect(mem.broken, '{"items": [broken');
  });

  test('orphaned images are removed on start, never after a failed load', () async {
    final mem = MemStorage();
    final s = AppStore(storage: mem);
    await s.load();
    final keep = await s.putBlob(Uint8List.fromList([1]), 'png');
    await s.putBlob(Uint8List.fromList([2]), 'png'); // orphan
    s.putItems([item('x', Category.top, 'Navy')..image = keep]);
    await s.flush();
    final s2 = AppStore(storage: mem);
    await s2.load();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(mem.blobs.keys, [keep]);
    // a broken closet file: nothing is deleted
    mem.db = '{broken';
    final s3 = AppStore(storage: mem);
    await s3.load();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(mem.blobs.keys, [keep]);
  });
}
