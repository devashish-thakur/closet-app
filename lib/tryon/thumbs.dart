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
  static const keep = 40; // pictures kept

  final _done = <String, Uint8List>{}; // newest last (a Dart map keeps insertion order)
  final _waiting = <String, Completer<Uint8List?>>{};
  final _queue = Queue<(String, TryOnBody, List<TryPiece>, Future<Uint8List?> Function(String), bool)>();
  bool _running = false;

  /// The key a picture is kept under: what it was made from.
  static String keyOf(TryOnBody body, List<TryPiece> pieces, bool plain) =>
      '${body.photo}|${body.clothes}|$plain|${pieces.map((p) => '${p.image}:${p.adjust}').join(',')}';

  /// Already made?
  Uint8List? ready(String key) => _done[key];

  /// The picture (a PNG [width] wide), made when its turn comes; null if it cannot be made.
  Future<Uint8List?> get(TryOnBody body, List<TryPiece> pieces, Future<Uint8List?> Function(String) blob, {bool plain = false}) {
    final key = keyOf(body, pieces, plain);
    final done = _done[key];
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
    // garments prepared for one batch are shared by its pictures, and let go when it is done
    final cache = PieceCache();
    while (_queue.isNotEmpty) {
      final (key, body, pieces, blob, plain) = _queue.removeFirst();
      Uint8List? png;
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
