// A try-on picture: the person's photo with the chosen clothes fitted over it, in layers.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import '../models.dart';
import 'fit.dart';

/// One thing to put on: a cutout and what it is.
class TryPiece {
  final String name;
  final String image; // blob key of the transparent PNG
  final Category category;
  final List<double>? joints; // the wearer's joints in cutout pixels, when cut from a worn photo
  final int? w, h; // the cutout's size when the joints were noted
  TryPiece({required this.name, required this.image, required this.category, this.joints, this.w, this.h});

  factory TryPiece.item(Item it) => TryPiece(name: it.name, image: it.image!, category: it.category, joints: it.joints, w: it.imageW, h: it.imageH);
  factory TryPiece.look(LookPiece p) => TryPiece(name: p.name, image: p.image, category: p.category, joints: p.joints, w: p.w, h: p.h);
}

/// Bottoms first, then tops and dresses, then outer layers: each is drawn over the ones before.
int tryOnLayer(Category c) => switch (c) {
  Category.bottom => 0,
  Category.top || Category.dress => 1,
  Category.outer => 2,
  _ => -1, // shoes and accessories are not placed on the body
};

class TryLayer {
  final TryPiece piece;
  final ui.Image image;
  final ui.Vertices vertices;
  TryLayer(this.piece, this.image, this.vertices);
}

class TryOnScene {
  final ui.Image body;
  final List<TryLayer> layers;
  final List<TryPiece> left; // pieces that could not be shown (shoes, accessories, no cutout)
  TryOnScene(this.body, this.layers, this.left);

  Size get size => Size(body.width.toDouble(), body.height.toDouble());

  void paint(Canvas canvas) {
    canvas.drawImage(body, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    for (final l in layers) {
      final paint = Paint()
        ..filterQuality = FilterQuality.medium
        ..shader = ui.ImageShader(l.image, TileMode.clamp, TileMode.clamp, Matrix4.identity().storage, filterQuality: FilterQuality.medium);
      canvas.drawVertices(l.vertices, BlendMode.srcOver, paint);
    }
  }

  /// The picture as a PNG (at the photo's own size).
  Future<Uint8List> png() async {
    final rec = ui.PictureRecorder();
    paint(Canvas(rec));
    final img = await rec.endRecording().toImage(body.width, body.height);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }

  void dispose() {
    body.dispose();
    for (final l in layers) {
      l.image.dispose();
      l.vertices.dispose();
    }
  }
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

/// Build the picture. [blob] reads a stored image by key.
Future<TryOnScene> buildTryOn(TryOnBody body, List<TryPiece> pieces, Future<Uint8List?> Function(String key) blob) async {
  final photo = await blob(body.photo);
  if (photo == null) throw StateError('The try-on photo is missing');
  final bodyImg = await _decode(photo);
  // joints were noted at the stored size; follow the picture if it decodes at another
  final kx = bodyImg.width / body.w, ky = bodyImg.height / body.h;
  final joints = [for (final j in jointsFromList(body.joints)) V2(j.x * kx, j.y * ky)];
  final ordered = [...pieces]..sort((a, b) => tryOnLayer(a.category).compareTo(tryOnLayer(b.category)));
  final layers = <TryLayer>[], left = <TryPiece>[];
  for (final p in ordered) {
    final bytes = tryOnLayer(p.category) < 0 ? null : await blob(p.image);
    if (bytes == null) {
      left.add(p);
      continue;
    }
    final img = await _decode(bytes);
    final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final mask = GarmentMask.fromRgba(img.width, img.height, rgba!.buffer.asUint8List());
    if (mask.rowRange == null) {
      img.dispose();
      left.add(p);
      continue;
    }
    List<V2>? wearer;
    if (p.joints != null && p.joints!.length == jointCount * 2) {
      final sx = img.width / (p.w ?? img.width), sy = img.height / (p.h ?? img.height);
      wearer = [for (final j in jointsFromList(p.joints!)) V2(j.x * sx, j.y * sy)];
    }
    final mesh = fitGarment(mask, joints, lower: p.category == Category.bottom, wearer: wearer);
    layers.add(TryLayer(p, img, ui.Vertices.raw(ui.VertexMode.triangles, mesh.dst, textureCoordinates: mesh.src, indices: mesh.indices)));
  }
  return TryOnScene(bodyImg, layers, left);
}

/// Draws a scene to fit its box.
class TryOnPainter extends CustomPainter {
  final TryOnScene scene;
  TryOnPainter(this.scene);
  @override
  void paint(Canvas canvas, Size size) {
    final s = scene.size;
    final k = (size.width / s.width) < (size.height / s.height) ? size.width / s.width : size.height / s.height;
    canvas.save();
    canvas.translate((size.width - s.width * k) / 2, (size.height - s.height * k) / 2);
    canvas.scale(k);
    canvas.clipRect(Offset.zero & s);
    scene.paint(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(TryOnPainter old) => old.scene != scene;
}
