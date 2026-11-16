import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path_provider/path_provider.dart';

import 'storage.dart';

Storage create() => IoStorage();

class IoStorage implements Storage {
  /// [root] and [temp] are for tests; the app uses its private and temporary folders.
  IoStorage({Directory? root, Directory? temp}) : _given = root, _temp = temp;
  final Directory? _given;
  Directory? _root;
  final Directory? _temp;
  Future<Directory> _tmp() async => _temp ?? await getTemporaryDirectory();

  Future<Directory> _dir() async {
    if (_root != null) return _root!;
    if (_given != null) {
      await Directory('${_given.path}/blobs').create(recursive: true);
      return _root = _given;
    }
    final d = Directory('${(await getApplicationSupportDirectory()).path}/fitted');
    await Directory('${d.path}/blobs').create(recursive: true);
    return _root = d;
  }

  var _seq = 0;
  Future<void> _atomic(File f, List<int> bytes) async {
    // a unique temporary file per write, so two writes can never interleave into one file
    final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}.${_seq++}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> keepBrokenDb() async {
    final f = File('${(await _dir()).path}/closet.json');
    if (await f.exists()) await f.copy('${(await _dir()).path}/closet.unreadable-${DateTime.now().millisecondsSinceEpoch}.json');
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
    final t = await _tmp();
    final f = File('${t.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  @override
  Future<String?> exportZip(String name, String dbJson, List<String> blobKeys) async {
    final d = await _dir();
    final t = await _tmp();
    final path = '${t.path}/$name';
    final zip = ZipFileEncoder()..create(path, level: 0); // images are already compressed
    zip.addArchiveFile(ArchiveFile.string('closet.json', dbJson));
    for (final k in blobKeys) {
      final f = File('${d.path}/blobs/$k');
      if (await f.exists()) await zip.addFile(f, 'blobs/$k', 0);
    }
    await zip.close();
    return path;
  }

  @override
  Future<String?> importZip(String path) async {
    final d = await _dir();
    final t = await _tmp();
    final out = Directory('${t.path}/restore-${DateTime.now().millisecondsSinceEpoch}');
    try {
      await extractFileToDisk(path, out.path);
      final db = File('${out.path}/closet.json');
      if (!await db.exists()) return null;
      final blobs = Directory('${out.path}/blobs');
      if (await blobs.exists()) {
        await for (final f in blobs.list()) {
          if (f is File) await f.copy('${d.path}/blobs/${f.uri.pathSegments.last}');
        }
      }
      return await db.readAsString();
    } finally {
      if (await out.exists()) await out.delete(recursive: true);
    }
  }

  @override
  Future<int> usage() async {
    var n = 0;
    await for (final f in Directory('${(await _dir()).path}/blobs').list()) {
      if (f is File) n += await f.length();
    }
    return n;
  }

  @override
  Future<List<String>> blobKeys() async {
    final out = <String>[];
    await for (final f in Directory('${(await _dir()).path}/blobs').list()) {
      final name = f.uri.pathSegments.last;
      if (f is File && !name.endsWith('.tmp')) out.add(name);
    }
    return out;
  }
}
