// Where the closet lives: one JSON file plus one file per image, in the app's private folder.
// (The web build keeps everything in memory; it is only a preview of the phone app.)
import 'dart:typed_data';

import 'storage_web.dart' if (dart.library.io) 'storage_io.dart' as impl;

abstract class Storage {
  Future<String?> readDb();
  Future<void> writeDb(String json);
  Future<Uint8List?> readBlob(String key);
  Future<void> writeBlob(String key, Uint8List bytes);
  Future<void> deleteBlob(String key);
  Future<void> wipe();

  /// Writes a file the user can share (backups). Returns its path, or null on web.
  Future<String?> exportFile(String name, Uint8List bytes);
}

Storage createStorage() => impl.create();
