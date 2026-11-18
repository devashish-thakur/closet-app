// Garment and outfit pictures: silhouettes, stored cutouts, product photos, the collage.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/colors.dart';
import '../logic/outfits.dart';
import '../models.dart';
import 'theme.dart';
import 'widgets.dart';

// ------------------------------------------------------------------ garment silhouettes
class SilShape {
  final String d;
  final Rect vb;
  const SilShape(this.d, this.vb);
}

const _box = Rect.fromLTWH(0, 0, 100, 100);
const _shapes = {
  'tee': SilShape('M30 18 L42 12 Q50 19 58 12 L70 18 L86 32 L76 42 L70 38 L70 88 L30 88 L30 38 L24 42 L14 32 Z', _box),
  'tube': SilShape('M30 30 Q50 34 70 30 L72 82 Q50 86 28 82 Z', Rect.fromLTWH(0, 15, 100, 80)),
  'shirt': SilShape('M32 14 L44 10 Q50 17 56 10 L68 14 L80 30 L90 74 L80 77 L70 42 L70 90 L30 90 L30 42 L20 77 L10 74 L20 30 Z', _box),
  'pants': SilShape('M30 10 L70 10 L74 90 L57 90 L50 36 L43 90 L26 90 Z', _box),
  'skirt': SilShape('M34 18 L66 18 L80 84 L20 84 Z', _box),
  'shorts': SilShape('M26 20 L74 20 L80 74 L56 76 L50 44 L44 76 L20 74 Z', _box),
  'dress': SilShape('M38 10 L44 10 L50 18 L56 10 L62 10 L62 34 L78 88 L22 88 L38 34 Z', _box),
  'jacket': SilShape('M32 14 L44 10 L50 30 L56 10 L68 14 L82 30 L88 76 L78 78 L70 44 L70 90 L52 90 L50 34 L48 90 L30 90 L30 44 L22 78 L12 76 L18 30 Z', _box),
  'shoe': SilShape('M10 64 L12 44 L30 44 L44 52 L62 54 Q86 56 90 68 L90 76 L10 76 Z', Rect.fromLTWH(0, 20, 100, 70)),
  'bag': SilShape('M20 42 L80 42 L85 88 L15 88 Z M33 42 Q33 16 50 16 Q67 16 67 42 L60 42 Q60 24 50 24 Q40 24 40 42 Z', _box),
  'belt': SilShape('M6 42 L94 42 L94 58 L6 58 Z M62 36 L80 36 L80 64 L62 64 Z', Rect.fromLTWH(0, 20, 100, 60)),
  'scarf': SilShape('M20 14 L80 14 L76 30 Q60 40 56 58 L62 92 L48 92 L44 60 Q40 40 24 30 Z', _box),
  'hat': SilShape('M30 58 Q30 26 50 26 Q70 26 70 58 Z M12 58 L88 58 Q88 68 50 68 Q12 68 12 58 Z', Rect.fromLTWH(0, 10, 100, 70)),
};

SilShape shapeFor(String? style, Category category) {
  final s = (style ?? '').toLowerCase();
  if (RegExp('jean|chino|trouser|pant|jogger').hasMatch(s)) return _shapes['pants']!;
  if (RegExp('tube|strapless|bandeau').hasMatch(s)) return _shapes['tube']!;
  if (s.contains('skirt')) return _shapes['skirt']!;
  if (s.contains('short')) return _shapes['shorts']!;
  if (s.contains('dress')) return _shapes['dress']!;
  if (RegExp('jacket|overshirt|blazer|cardigan|coat').hasMatch(s)) return _shapes['jacket']!;
  if (RegExp('shirt|blouse|sweater|polo|long sleeve').hasMatch(s) && !RegExp('tee|t-shirt').hasMatch(s)) return _shapes['shirt']!;
  if (RegExp('sneaker|loafer|boot|sandal|shoe|heel').hasMatch(s)) return _shapes['shoe']!;
  if (s.contains('belt')) return _shapes['belt']!;
  if (s.contains('scarf')) return _shapes['scarf']!;
  if (s.contains('hat') || s.contains('cap')) return _shapes['hat']!;
  return switch (category) {
    Category.top => _shapes['tee']!,
    Category.bottom => _shapes['pants']!,
    Category.dress => _shapes['dress']!,
    Category.outer => _shapes['jacket']!,
    Category.shoes => _shapes['shoe']!,
    Category.accessory => _shapes['bag']!,
  };
}

final Map<String, Path> _pathCache = {};
Path _parse(String d) => _pathCache.putIfAbsent(d, () {
  final p = Path();
  final tok = RegExp(r'[MLQZ]|-?\d+(\.\d+)?').allMatches(d).map((m) => m.group(0)!).toList();
  var i = 0;
  double n() => double.parse(tok[i++]);
  while (i < tok.length) {
    final c = tok[i++];
    switch (c) {
      case 'M':
        p.moveTo(n(), n());
      case 'L':
        p.lineTo(n(), n());
      case 'Q':
        p.quadraticBezierTo(n(), n(), n(), n());
      case 'Z':
        p.close();
    }
  }
  return p;
});

class _SilPainter extends CustomPainter {
  final SilShape shape;
  final String hex;
  _SilPainter(this.shape, this.hex);
  @override
  void paint(Canvas canvas, Size size) {
    final vb = shape.vb;
    final k = size.width / vb.width;
    canvas.save();
    canvas.scale(k);
    canvas.translate(-vb.left, -vb.top);
    final path = _parse(shape.d);
    canvas.drawPath(path, Paint()..color = hexColor(hex));
    final c = hexToRgb(hex);
    final light = c[0] + c[1] + c[2] > 690;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round
        ..color = light ? T.borderStrong : darken(hex),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SilPainter o) => o.hex != hex || o.shape != shape;
}

class Silhouette extends StatelessWidget {
  final String? style;
  final Category category;
  final String hex;
  final double size;
  const Silhouette({super.key, this.style, required this.category, required this.hex, this.size = 100});
  @override
  Widget build(BuildContext context) {
    final s = shapeFor(style, category);
    return CustomPaint(size: Size(size, size * s.vb.height / s.vb.width), painter: _SilPainter(s, hex));
  }
}

/// An image stored on the phone (cutout PNG or photo crop).
class BlobImage extends StatefulWidget {
  final String blobKey;
  final BoxFit fit;
  final double? width, height;

  /// Decode at about this many logical pixels wide (saves memory for thumbnails).
  final double? decodeWidth;
  const BlobImage(this.blobKey, {super.key, this.fit = BoxFit.contain, this.width, this.height, this.decodeWidth});
  @override
  State<BlobImage> createState() => _BlobImageState();
}

class _BlobImageState extends State<BlobImage> {
  Uint8List? bytes;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BlobImage old) {
    super.didUpdateWidget(old);
    if (old.blobKey != widget.blobKey) _load();
  }

  void _load() {
    final s = context.storeRead;
    bytes = s.cachedBlob(widget.blobKey);
    if (bytes == null) {
      s.blob(widget.blobKey).then((b) {
        if (mounted) setState(() => bytes = b);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (bytes == null) return Shimmer(width: widget.width ?? 80, height: widget.height ?? 96);
    return Image.memory(
      bytes!,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      cacheWidth: widget.decodeWidth == null ? null : (widget.decodeWidth! * MediaQuery.devicePixelRatioOf(context)).round(),
      frameBuilder: (context, child, frame, sync) =>
          sync ? child : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 260), curve: Curves.easeOut, child: child),
    );
  }
}

/// An owned item: its real cutout, or a silhouette until it has a photo.
class ItemArt extends StatelessWidget {
  final Item item;
  final double size;
  const ItemArt({super.key, required this.item, this.size = 100});
  @override
  Widget build(BuildContext context) {
    if (item.image != null) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: size, maxHeight: size * 1.15),
        child: BlobImage(item.image!, decodeWidth: size),
      );
    }
    return Silhouette(style: item.style, category: item.category, hex: item.colours.isNotEmpty ? item.colours.first.hex : '#8c8f96', size: size);
  }
}

class PieceArt extends StatelessWidget {
  final Piece piece;
  final double size;
  const PieceArt({super.key, required this.piece, required this.size});
  @override
  Widget build(BuildContext context) {
    if (piece.item != null) return ItemArt(item: piece.item!, size: size);
    if (piece.product != null) return ProductArt(product: piece.product!, size: size);
    return Silhouette(style: piece.style, category: piece.category, hex: piece.colour.hex, size: size);
  }
}

/// A shop product: the feed's photo when it has one, otherwise the drawn outline.
class ProductArt extends StatelessWidget {
  final Product product;
  final double size;
  const ProductArt({super.key, required this.product, required this.size});
  @override
  Widget build(BuildContext context) {
    final sil = Silhouette(style: product.style, category: product.category, hex: product.colourHex, size: size);
    final url = product.image;
    if (url == null) return sil;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 10),
      child: Image.network(
        url,
        width: size,
        height: size * 1.15,
        fit: BoxFit.contain,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        loadingBuilder: (context, child, p) => p == null ? child : Shimmer(width: size, height: size * 1.15),
        errorBuilder: (context, _, _) => sil,
      ),
    );
  }
}

/// Flat-lay of an outfit: top left, bottom right, shoes at the bottom, layer behind.
class Collage extends StatelessWidget {
  final List<Piece> pieces;
  final double height;
  final Color? bg;
  const Collage({super.key, required this.pieces, this.height = 196, this.bg});
  Piece? _f(bool Function(Piece) t) {
    for (final p in pieces) {
      if (t(p)) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final k = height / 196;
    final top = _f((p) => p.category == Category.top || p.category == Category.dress);
    final bottom = _f((p) => p.category == Category.bottom);
    final shoes = _f((p) => p.category == Category.shoes);
    final outer = _f((p) => p.category == Category.outer);
    final extra = _f((p) => p.category == Category.accessory);
    return Semantics(
      label: pieces.isEmpty ? 'Empty outfit' : 'Outfit: ${pieces.map((p) => p.name).join(', ')}',
      image: true,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: height,
          // on dark, one mid-grey stage so both black and white clothes stand out
          color: T.dark ? const Color(0xFF5A5A64) : (bg ?? T.fill),
          child: LayoutBuilder(
            builder: (context, c) {
              final W = c.maxWidth;
              Widget box(double l, double t, double w, double h, Piece p, double size) => Positioned(
                left: W * l / 100,
                top: t * k,
                width: W * w / 100,
                height: h * k,
                child: Center(
                  child: PieceArt(piece: p, size: size),
                ),
              );
              return Stack(
                children: [
                  if (outer != null) box(2, 4, 40, 120, outer, 110 * k),
                  if (bottom != null) box(52, 10, 40, 176, bottom, 160 * k),
                  if (top != null) box(outer != null ? 22 : 6, 8, 44, 140 * (bottom != null ? 1 : 1.3), top, (bottom != null ? 120 : 170) * k),
                  if (shoes != null) box(bottom != null ? 10 : 58, 130, 34, 60, shoes, 84 * k),
                  if (extra != null) box(bottom != null ? 38 : 60, bottom != null ? 128 : 20, 22, 62, extra, 54 * k),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
