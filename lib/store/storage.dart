// Where the closet lives: one JSON file plus one file per image, in the app's private folder.
// (The web build keeps everything in memory; it is only a preview of the phone app.)
import 'dart:typed_data';

import 'storage_web.dart' if (dart.library.io) 'storage_io.dart' as impl;

abstract class Storage {
  Future<String?> readDb();

  /// Keep a copy of a closet file that could not be read, before anything overwrites it.
  Future<void> keepBrokenDb();
  Future<void> writeDb(String json);
  Future<Uint8List?> readBlob(String key);
  Future<void> writeBlob(String key, Uint8List bytes);
  Future<void> deleteBlob(String key);
  Future<void> wipe();

  /// Writes a file the user can share (backups). Returns its path, or null on web.
  Future<String?> exportFile(String name, Uint8List bytes);

  /// Backup as a .zip: closet.json plus every image file, streamed from disk (no big strings in
  /// memory). Returns the path, or null where files are not available (web).
  Future<String?> exportZip(String name, String dbJson, List<String> blobKeys);

  /// Bytes used by the closet's images on this device.
  Future<int> usage();

  /// Keys of all stored images.
  Future<List<String>> blobKeys();

  /// Restores the images from a backup .zip and returns its closet.json, or null if it is not one.
  Future<String?> importZip(String path);
}

Storage createStorage() => impl.create();
