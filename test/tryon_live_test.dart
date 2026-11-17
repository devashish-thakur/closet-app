import 'dart:typed_data';

import 'package:fitted/tryon/frames.dart';
import 'package:fitted/tryon/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// A 4x2 BGRA frame (as an iPhone streams): red top-left, the rest blue; 8 bytes of padding per row.
  CameraFrame bgra() {
    const w = 4, h = 2, row = w * 4 + 8;
    final p = Uint8List(row * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * row + x * 4;
        final red = x == 0 && y == 0;
        p[i] = red ? 0 : 255; // B
        p[i + 1] = 0; // G
        p[i + 2] = red ? 255 : 0; // R
        p[i + 3] = 255;
      }
    }
    return CameraFrame(w, h, 'bgra8888', [p], [row], [4]);
  }

  List<int> px(dynamic img, int x, int y) => (img.rgb as Uint8List).sublist((y * (img.w as int) + x) * 3, (y * (img.w as int) + x) * 3 + 3);

  test('frames are turned upright: the red corner goes where a clockwise turn puts it', () {
    final f = bgra();
    final r0 = frameToRgb(f, 0, 100);
    expect([r0.w, r0.h], [4, 2]);
    expect(px(r0, 0, 0), [255, 0, 0]);
    final r90 = frameToRgb(f, 90, 100);
    expect([r90.w, r90.h], [2, 4]);
    expect(px(r90, 1, 0), [255, 0, 0]); // top-left -> top-right
    final r180 = frameToRgb(f, 180, 100);
    expect(px(r180, 3, 1), [255, 0, 0]); // -> bottom-right
    final r270 = frameToRgb(f, 270, 100);
    expect([r270.w, r270.h], [2, 4]);
    expect(px(r270, 0, 3), [255, 0, 0]); // -> bottom-left
    expect(px(r270, 1, 0), [0, 0, 255]);
  });

  test('YUV frames (Android) give the right colours, with interleaved chroma, shrunk', () {
    // 8x8, grey Y=128 everywhere; chroma for pure red-ish: V high, U low (pixel stride 2, as CameraX)
    const w = 8, h = 8;
    final y = Uint8List(w * h)..fillRange(0, w * h, 128);
    final uv = Uint8List(w * h ~/ 2);
    final u = Uint8List.view(uv.buffer, 0), v = Uint8List.view(uv.buffer, 1);
    for (var i = 0; i < uv.length; i += 2) {
      uv[i] = 90; // U
      uv[i + 1] = 200; // V
    }
    final f = CameraFrame(w, h, 'yuv420', [y, u, v], [w, w, w], [1, 2, 2]);
    final img = frameToRgb(f, 90, 4); // shrunk by 2
    expect([img.w, img.h], [4, 4]);
    final c = px(img, 1, 1);
    expect(c[0], greaterThan(200)); // red
    expect(c[2], lessThan(80)); // little blue
  });

  test('which way to turn a phone\'s frames: the sensor angle first when the frame lies on its side', () {
    expect(rotationGuesses(270, frameIsLandscape: true, screenIsPortrait: true), [270, 90, 0, 180]);
    expect(rotationGuesses(90, frameIsLandscape: false, screenIsPortrait: true).first, 0);
  });

  test('joints are smoothed, but a big move starts again', () {
    final s = JointSmoother(keep: 0.5);
    expect(s.add([0, 0]), [0, 0]);
    expect(s.add([10, 10], jump: 50), [5, 5]);
    expect(s.add([300, 300], jump: 50), [300, 300]);
  });

  test('the overlay lands where the cover-fitted preview shows the frame, mirrored when it is', () {
    // a 1080x1920 preview shown in a 390x844 box, fits made on a 180x320 frame
    final p = LiveOverlayPainter(const [], frameW: 180, frameH: 320, viewW: 1080, viewH: 1920, mirror: false, version: 0);
    const box = Size(390, 844);
    Offset map(LiveOverlayPainter p, Offset f) {
      final m = p.transform(box);
      final v = m.storage;
      return Offset(v[0] * f.dx + v[4] * f.dy + v[12], v[1] * f.dx + v[5] * f.dy + v[13]);
    }

    // the frame's centre is the box's centre; its top edge is the box's top (the sides are cropped)
    expect(map(p, const Offset(90, 160)), within(distance: 0.01, from: const Offset(195, 422)));
    expect(map(p, const Offset(90, 0)).dy, closeTo(0, 0.01));
    final mirrored = LiveOverlayPainter(const [], frameW: 180, frameH: 320, viewW: 1080, viewH: 1920, mirror: true, version: 0);
    final a = map(p, const Offset(40, 100)), b = map(mirrored, const Offset(40, 100));
    expect(a.dx + b.dx, closeTo(390, 0.01)); // the same point, on the other side
    expect(a.dy, closeTo(b.dy, 0.01));
  });
}
