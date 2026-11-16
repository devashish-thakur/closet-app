import 'dart:typed_data';

import 'storage.dart';

Storage create() => _MemoryStorage();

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
