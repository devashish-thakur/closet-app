import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'storage.dart';

Storage create() => _IoStorage();

class _IoStorage implements Storage {
  Directory? _root;

  Future<Directory> _dir() async {
    if (_root != null) return _root!;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/fitted');
    await Directory('${d.path}/blobs').create(recursive: true);
    return _root = d;
  }

  Future<void> _atomic(File f, List<int> bytes) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<String?> readDb() async {
    final f = File('${(await _dir()).path}/closet.json');
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> writeDb(String json) async => _atomic(File('${(await _dir()).path}/closet.json'), utf8.encode(json));

  @override
  Future<Uint8List?> readBlob(String key) async {
    final f = File('${(await _dir()).path}/blobs/$key');
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> writeBlob(String key, Uint8List bytes) async => _atomic(File('${(await _dir()).path}/blobs/$key'), bytes);

  @override
  Future<void> deleteBlob(String key) async {
    final f = File('${(await _dir()).path}/blobs/$key');
    if (await f.exists()) await f.delete();
  }

  @override
  Future<void> wipe() async {
    final d = await _dir();
    if (await d.exists()) await d.delete(recursive: true);
    _root = null;
    await _dir();
  }

  @override
  Future<String?> exportFile(String name, Uint8List bytes) async {
    final t = await getTemporaryDirectory();
    final f = File('${t.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }
}
