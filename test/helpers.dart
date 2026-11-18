import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

/// A top laid out flat, as a cutout PNG: its body, and its sleeves out past it on both sides (a
/// plain block would be taken for one folded, and not tried on).
Uint8List teePng(int w, int h, int r, int g, int b) {
  final i = im.Image(width: w, height: h, numChannels: 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final body = x >= w * 0.25 && x < w * 0.75, sleeve = y < h * 0.35;
      if (body || sleeve) i.setPixelRgba(x, y, r, g, b, 255);
    }
  }
  return im.encodePng(i);
}

/// Lets real background work (isolates) finish, then settles animations.
Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  await t.pump();
  await t.pumpAndSettle();
}
