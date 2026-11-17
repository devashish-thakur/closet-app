// The live try-on preview: the chosen clothes drawn over the camera picture, following the
// person as they move (fitted again on every frame the pose finder reads).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'compose.dart' show isClothesKind;
import 'fit.dart';
import 'scene.dart';

/// The clothes fitted to one frame's joints, in drawing order.
List<(PreparedPiece, FitMesh)> fitAll(List<PreparedPiece> pieces, List<V2> joints) {
  final ordered = [...pieces]..sort((a, b) => a.kind.compareTo(b.kind));
  final out = <(PreparedPiece, FitMesh)>[];
  for (final p in ordered) {
    if (!isClothesKind(p.kind)) continue; // shoes and bags show in the picture, not live
    final mesh = p.fit(joints);
    p.piece.adjust.apply(mesh, joints, lower: p.lower); // the person's own nudges
    out.add((p, mesh));
  }
  return out;
}

/// Draws fitted clothes over a camera preview. The preview shows the camera's picture
/// ([viewW] x [viewH]) scaled to cover the box; the fits are in frame pixels ([frameW] x
/// [frameH], the same picture at another size), mirrored when the preview is.
class LiveOverlayPainter extends CustomPainter {
  final List<(PreparedPiece, FitMesh)> fits;
  final double frameW, frameH, viewW, viewH;
  final bool mirror;
  final int version; // repaint when this changes
  LiveOverlayPainter(this.fits, {required this.frameW, required this.frameH, required this.viewW, required this.viewH, required this.mirror, required this.version});

  /// From frame pixels to the box, as the preview is shown (BoxFit.cover, centred).
  Matrix4 transform(Size size) {
    final k = math.max(size.width / viewW, size.height / viewH);
    final m = Matrix4.identity()
      ..translateByDouble((size.width - viewW * k) / 2, (size.height - viewH * k) / 2, 0, 1)
      ..scaleByDouble(k * viewW / frameW, k * viewH / frameH, 1, 1);
    if (mirror) {
      m
        ..translateByDouble(frameW, 0, 0, 1)
        ..scaleByDouble(-1, 1, 1, 1);
    }
    return m;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (fits.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.transform(transform(size).storage);
    for (final (p, mesh) in fits) {
      final v = meshVertices(mesh);
      canvas.drawVertices(v, BlendMode.srcOver, garmentPaint(p.image));
      v.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LiveOverlayPainter old) => old.version != version || old.mirror != mirror;
}

/// A frame's picture size for the preview's own: the frame keeps its pixels, only its scale differs.
ui.Size frameSizeOf(int w, int h) => ui.Size(w.toDouble(), h.toDouble());
