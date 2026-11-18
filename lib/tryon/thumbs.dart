// Small try-on pictures of saved outfits ("On you"), made one at a time and kept in memory.
import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'scene.dart';

class TryOnThumbs {
  TryOnThumbs._();
  static final TryOnThumbs instance = TryOnThumbs._();

  static const width = 360; // pixels: enough for a grid cell on any phone
  static const keep = 60; // pictures kept (the least recently used go first)
  static const garmentsPerBatch = 8; // garments kept prepared at once while pictures are made

  final _done = <String, Uint8List>{}; // newest last (a Dart map keeps insertion order)
  final _waiting = <String, Completer<Uint8List?>>{};
  final _queue = Queue<(String, TryOnBody, List<TryPiece>, Future<Uint8List?> Function(String), bool)>();
  bool _running = false;

  /// The key a picture is kept under: what it was made from.
  static String keyOf(TryOnBody body, List<TryPiece> pieces, bool plain) =>
      '${body.photo}|${body.clothes}|$plain|${pieces.map((p) => '${p.image}:${p.category.name}:${p.style}:${p.adjust}').join(',')}';

  /// Already made? (Seen now: kept longer.)
  Uint8List? ready(String key) {
    final png = _done.remove(key);
    if (png != null) _done[key] = png;
    return png;
  }

  /// What each place on screen wants now ([owner], e.g. an outfit's id): a picture asked for
  /// earlier that nobody wants any more is skipped when its turn comes.
  final _wanted = <String, String>{};

  /// The picture (a PNG [width] wide), made when its turn comes; null if it cannot be made, or is
  /// no longer wanted by [owner] when its turn comes.
  Future<Uint8List?> get(String owner, TryOnBody body, List<TryPiece> pieces, Future<Uint8List?> Function(String) blob, {bool plain = false}) {
    final key = keyOf(body, pieces, plain);
    _wanted[owner] = key;
    final done = ready(key);
    if (done != null) return Future.value(done);
    final w = _waiting[key];
    if (w != null) return w.future;
    final c = _waiting[key] = Completer<Uint8List?>();
    _queue.add((key, body, pieces, blob, plain));
    if (!_running) unawaited(_run());
    return c.future;
  }

  Future<void> _run() async {
    _running = true;
    // garments prepared are shared by the next few pictures, then let go (a big closet's garments
    // are never all held at once)
    var cache = PieceCache();
    var made = 0;
    while (_queue.isNotEmpty) {
      final (key, body, pieces, blob, plain) = _queue.removeFirst();
      Uint8List? png;
      if (!_wanted.containsValue(key)) {
        _waiting.remove(key)?.complete(null); // out of date: an adjustment, a new photo
        continue;
      }
      if (++made % garmentsPerBatch == 0) {
        cache.dispose();
        cache = PieceCache();
      }
      try {
        final scene = await buildTryOn(body, pieces, blob, plain: plain, cache: cache);
        try {
          png = await _shrink(scene.picture);
        } finally {
          scene.dispose();
        }
        _done[key] = png;
        while (_done.length > keep) {
          _done.remove(_done.keys.first);
        }
      } catch (e) {
        debugPrint('Could not make the try-on picture: $e');
      }
      _waiting.remove(key)?.complete(png);
      // (the browser has one thread: let the page breathe between pictures)
      await Future<void>.delayed(kIsWeb ? const Duration(milliseconds: 120) : Duration.zero);
    }
    cache.dispose();
    _running = false;
  }

  Future<Uint8List> _shrink(ui.Image img) async {
    final k = width / img.width;
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    c.scale(k);
    c.drawImage(img, ui.Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.medium);
    final small = await rec.endRecording().toImage(width, (img.height * k).round());
    final data = await small.toByteData(format: ui.ImageByteFormat.png);
    small.dispose();
    return data!.buffer.asUint8List();
  }

  /// Forget everything (a new photo; the closet was replaced).
  void clear() {
    _done.clear();
  }
}
