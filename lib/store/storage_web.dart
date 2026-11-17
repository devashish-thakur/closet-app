// The web build keeps the closet in the browser (IndexedDB), so it is still there on the next
// visit. Where the browser refuses storage (a private window, blocked site data) it falls back to
// memory for this visit only.
import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'storage.dart';

Storage create() => _BrowserStorage();

class _BrowserStorage implements Storage {
  static const _dbName = 'fitted', _store = 'kv', _dbKey = 'db', _blob = 'b:';
  final _memory = _MemoryStorage();
  Future<web.IDBDatabase?>? _opening;

  Future<web.IDBDatabase?> get _db => _opening ??= _open();

  Future<web.IDBDatabase?> _open() {
    final done = Completer<web.IDBDatabase?>();
    try {
      final req = web.window.indexedDB.open(_dbName, 1);
      req.onupgradeneeded = ((web.Event _) {
        (req.result as web.IDBDatabase).createObjectStore(_store);
      }).toJS;
      req.onsuccess = ((web.Event _) {
        if (!done.isCompleted) done.complete(req.result as web.IDBDatabase);
      }).toJS;
      req.onerror = ((web.Event _) {
        if (!done.isCompleted) done.complete(null);
      }).toJS;
      req.onblocked = ((web.Event _) {
        if (!done.isCompleted) done.complete(null);
      }).toJS;
    } catch (_) {
      if (!done.isCompleted) done.complete(null);
    }
    return done.future;
  }

  Future<JSAny?> _run(web.IDBRequest req) {
    final done = Completer<JSAny?>();
    req.onsuccess = ((web.Event _) => done.complete(req.result)).toJS;
    req.onerror = ((web.Event _) => done.completeError(StateError('Browser storage refused: ${req.error?.message}'))).toJS;
    return done.future;
  }

  web.IDBObjectStore _kv(web.IDBDatabase db, String mode) => db.transaction(_store.toJS, mode).objectStore(_store);

  Future<JSAny?> _get(String key) async {
    final db = await _db;
    if (db == null) return null;
    return _run(_kv(db, 'readonly').get(key.toJS));
  }

  Future<bool> _put(String key, JSAny value) async {
    final db = await _db;
    if (db == null) return false;
    await _run(_kv(db, 'readwrite').put(value, key.toJS));
    return true;
  }

  Future<bool> _delete(String key) async {
    final db = await _db;
    if (db == null) return false;
    await _run(_kv(db, 'readwrite').delete(key.toJS));
    return true;
  }

  Future<List<String>?> _keys() async {
    final db = await _db;
    if (db == null) return null;
    final r = await _run(_kv(db, 'readonly').getAllKeys());
    return (r as JSArray<JSAny?>).toDart.map((k) => (k as JSString).toDart).toList();
  }

  @override
  Future<String?> readDb() async => (await _get(_dbKey) as JSString?)?.toDart ?? await _memory.readDb();

  @override
  Future<void> keepBrokenDb() async {
    final old = await _get(_dbKey);
    if (old != null) await _put('db.unreadable.${DateTime.now().millisecondsSinceEpoch}', old);
  }

  @override
  Future<void> writeDb(String json) async {
    if (!await _put(_dbKey, json.toJS)) await _memory.writeDb(json);
  }

  @override
  Future<Uint8List?> readBlob(String key) async => (await _get('$_blob$key') as JSUint8Array?)?.toDart ?? await _memory.readBlob(key);

  @override
  Future<void> writeBlob(String key, Uint8List bytes) async {
    if (!await _put('$_blob$key', bytes.toJS)) await _memory.writeBlob(key, bytes);
  }

  @override
  Future<void> deleteBlob(String key) async {
    if (!await _delete('$_blob$key')) await _memory.deleteBlob(key);
  }

  @override
  Future<void> wipe() async {
    final db = await _db;
    if (db != null) await _run(_kv(db, 'readwrite').clear());
    await _memory.wipe();
  }

  @override
  Future<List<String>> blobKeys() async {
    final keys = await _keys();
    if (keys == null) return _memory.blobKeys();
    return [for (final k in keys) if (k.startsWith(_blob)) k.substring(_blob.length)];
  }

  @override
  Future<int> usage() async {
    var n = 0;
    for (final k in await blobKeys()) {
      n += (await readBlob(k))?.length ?? 0;
    }
    return n;
  }

  // backups are files: the phone app makes them
  @override
  Future<String?> exportFile(String name, Uint8List bytes) async => null;
  @override
  Future<String?> exportZip(String name, String dbJson, List<String> blobKeys) async => null;
  @override
  Future<String?> importZip(String path) async => null;
}

class _MemoryStorage implements Storage {
  String? _db;
  final Map<String, Uint8List> _blobs = {};
  @override
  Future<String?> readDb() async => _db;
  @override
  Future<void> keepBrokenDb() async {}
  @override
  Future<void> writeDb(String json) async => _db = json;
  @override
  Future<Uint8List?> readBlob(String key) async => _blobs[key];
  @override
  Future<void> writeBlob(String key, Uint8List bytes) async => _blobs[key] = bytes;
  @override
  Future<void> deleteBlob(String key) async => _blobs.remove(key);
  @override
  Future<void> wipe() async {
    _db = null;
    _blobs.clear();
  }

  @override
  Future<String?> exportFile(String name, Uint8List bytes) async => null;
  @override
  Future<String?> exportZip(String name, String dbJson, List<String> blobKeys) async => null;
  @override
  Future<String?> importZip(String path) async => null;
  @override
  Future<List<String>> blobKeys() async => _blobs.keys.toList();
  @override
  Future<int> usage() async => _blobs.values.fold<int>(0, (a, b) => a + b.length);
}
