// Shared UI: store access, buttons, chips, pills, garment art, the outfit collage.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/colors.dart';
import '../logic/outfits.dart';
import '../models.dart';
import '../store/app_store.dart';
import 'motion.dart';
import 'theme.dart';

export 'motion.dart';

// ------------------------------------------------------------------ store access
class AppScope extends InheritedNotifier<AppStore> {
  const AppScope({super.key, required AppStore store, required super.child}) : super(notifier: store);
  static AppStore watch(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppStore read(BuildContext c) => (c.getElementForInheritedWidgetOfExactType<AppScope>()!.widget as AppScope).notifier!;
}

extension StoreX on BuildContext {
  AppStore get store => AppScope.watch(this);
  AppStore get storeRead => AppScope.read(this);
  void go(String route) => Navigator.of(this).pushNamed(route);
  void toast(String msg, {VoidCallback? undo}) {
    final m = ScaffoldMessenger.maybeOf(this);
    m?.hideCurrentSnackBar();
    Haptics.success();
    m?.showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: Duration(milliseconds: undo != null ? 5000 : 2600),
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 96),
        action: undo == null ? null : SnackBarAction(label: 'Undo', textColor: const Color(0xFFB9AEFF), onPressed: undo),
      ),
    );
  }
}

// ------------------------------------------------------------------ icons
class I {
  static const back = Icons.arrow_back_ios_new_rounded;
  static const close = Icons.close_rounded;
  static const chevron = Icons.chevron_right_rounded;
  static const search = Icons.search_rounded;
  static const plus = Icons.add_rounded;
  static const check = Icons.check_rounded;
  static const hanger = Icons.checkroom_outlined;
  static const layers = Icons.layers_outlined;
  static const bag = Icons.shopping_bag_outlined;
  static const user = Icons.person_outline_rounded;
  static const photo = Icons.photo_library_outlined;
  static const camera = Icons.photo_camera_outlined;
  static const lock = Icons.lock_outline_rounded;
  static const heart = Icons.favorite_border_rounded;
  static const heartFull = Icons.favorite_rounded;
  static const bell = Icons.notifications_none_rounded;
  static const bellOn = Icons.notifications_active_rounded;
  static const gear = Icons.settings_outlined;
  static const edit = Icons.edit_outlined;
  static const more = Icons.more_horiz_rounded;
  static const shuffle = Icons.shuffle_rounded;
  static const external = Icons.open_in_new_rounded;
  static const info = Icons.info_outline_rounded;
  static const trend = Icons.trending_down_rounded;
  static const sun = Icons.wb_sunny_outlined;
  static const moon = Icons.bedtime_outlined;
  static const briefcase = Icons.work_outline_rounded;
  static const undo = Icons.undo_rounded;
  static const split = Icons.compare_rounded;
  static const trash = Icons.delete_outline_rounded;
  static const download = Icons.download_rounded;
  static const upload = Icons.upload_rounded;
  static const pin = Icons.place_outlined;
}

// ------------------------------------------------------------------ colours
Color hexColor(String hex) {
  final c = hexToRgb(hex);
  return Color.fromARGB(255, c[0], c[1], c[2]);
}

Color darken(String hex, [double f = 0.78]) {
  final c = hexToRgb(hex);
  return Color.fromARGB(255, (c[0] * f).round(), (c[1] * f).round(), (c[2] * f).round());
}

/// Soft tile background derived from a garment colour.
Color tint(String hex, [double mix = 0.86]) {
  final c = hexToRgb(hex);
  int m(int v, int base) => (v * (1 - mix) + base * mix).round();
  return Color.fromARGB(255, m(c[0], 244), m(c[1], 242), m(c[2], 240));
}

Color tileBg(Item? item, [String? hex]) => tint(hex ?? (item != null && item.colours.isNotEmpty ? item.colours.first.hex : '#d0d0d6'));

// ------------------------------------------------------------------ garment silhouettes
class SilShape {
  final String d;
  final Rect vb;
  const SilShape(this.d, this.vb);
}

const _box = Rect.fromLTWH(0, 0, 100, 100);
const _shapes = {
  'tee': SilShape('M30 18 L42 12 Q50 19 58 12 L70 18 L86 32 L76 42 L70 38 L70 88 L30 88 L30 38 L24 42 L14 32 Z', _box),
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
  if (s.contains('skirt')) return _shapes['skirt']!;
  if (s.contains('short')) return _shapes['shorts']!;
  if (s.contains('dress')) return _shapes['dress']!;
  if (RegExp('jacket|overshirt|blazer|cardigan|coat').hasMatch(s)) return _shapes['jacket']!;
  if (RegExp('shirt|blouse|sweater|polo').hasMatch(s) && !RegExp('tee|t-shirt').hasMatch(s)) return _shapes['shirt']!;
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
        ..color = light ? const Color(0xFFCFCFD6) : darken(hex),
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
  final Color bg;
  const Collage({super.key, required this.pieces, this.height = 196, this.bg = const Color(0xFFE8E8EC)});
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
          color: bg,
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

// ------------------------------------------------------------------ controls
enum BtnKind { ink, accent, ghost, link, danger }

class Btn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final BtnKind kind;
  final bool small, block;
  final IconData? icon, trailing;
  final Color? color;
  const Btn(this.label, {super.key, this.onTap, this.kind = BtnKind.ink, this.small = false, this.block = false, this.icon, this.trailing, this.color});
  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (kind) {
      BtnKind.ink => (T.ink, Colors.white, Colors.transparent),
      BtnKind.accent => (T.accent, Colors.white, Colors.transparent),
      BtnKind.ghost => (T.card, T.ink, const Color(0xFFDADAE0)),
      BtnKind.link => (Colors.transparent, color ?? T.accent, Colors.transparent),
      BtnKind.danger => (T.card, T.danger, const Color(0xFFF3C9BC)),
    };
    final h = kind == BtnKind.link ? 44.0 : (small ? 40.0 : 54.0);
    final r = small ? 14.0 : 18.0;
    final child = Row(
      mainAxisSize: block ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: small ? 17 : 19, color: fg), const SizedBox(width: 8)],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: T.body, fontSize: small ? 14 : 16, fontWeight: FontWeight.w600, color: color ?? fg),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), Icon(trailing, size: 18, color: fg)],
      ],
    );
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  Haptics.tap();
                  onTap!();
                },
          child: Container(
            height: h,
            width: block ? double.infinity : null,
            padding: EdgeInsets.symmetric(horizontal: kind == BtnKind.link ? 8 : (small ? 14 : 20)),
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );
  }
}

class IconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String label;
  final bool glass;
  final Color? bg, fg, borderColor;
  final double size;
  final Widget? badge;
  final Widget? child;
  const IconBtn(
    this.icon, {
    super.key,
    this.onTap,
    required this.label,
    this.glass = false,
    this.bg,
    this.fg,
    this.borderColor,
    this.size = 44,
    this.badge,
    this.child,
  });
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: bg ?? (glass ? Colors.white.withValues(alpha: 0.9) : T.card),
        shape: CircleBorder(
          side: glass || bg != null ? BorderSide(color: borderColor ?? Colors.transparent) : BorderSide(color: borderColor ?? T.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                child ?? Icon(icon, size: size * 0.48, color: fg ?? T.ink),
                if (badge != null) Positioned(right: 9, top: 9, child: badge!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FChip extends StatelessWidget {
  final String label;
  final bool on, soft;
  final VoidCallback? onTap;
  final Widget? leading, trailing;
  final String? count;
  const FChip(this.label, {super.key, this.on = false, this.soft = false, this.onTap, this.leading, this.trailing, this.count});
  @override
  Widget build(BuildContext context) {
    final bg = on ? (soft ? T.accentSoft : T.ink) : T.card;
    final fg = on ? (soft ? T.accentInk : Colors.white) : T.ink;
    final bd = on ? (soft ? T.accentSoft : T.ink) : const Color(0xFFDADAE0);
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: bg,
        shape: StadiumBorder(side: BorderSide(color: bd)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  Haptics.tap();
                  onTap!();
                },
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 6)],
                Text(
                  label,
                  style: TextStyle(fontFamily: T.body, fontSize: 13, fontWeight: FontWeight.w600, color: fg),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    count!,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg.withValues(alpha: 0.7)),
                  ),
                ],
                if (trailing != null) ...[const SizedBox(width: 6), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum Tone { grey, ok, warn, accent, dark }

class Pill extends StatelessWidget {
  final String text;
  final Tone tone;
  final IconData? icon;
  final Color? bg;
  const Pill(this.text, {super.key, this.tone = Tone.grey, this.icon, this.bg});
  @override
  Widget build(BuildContext context) {
    final (b, f) = switch (tone) {
      Tone.grey => (T.greyPill, T.greyPillInk),
      Tone.ok => (T.okSoft, T.okInk),
      Tone.warn => (T.warnSoft, T.warnInk),
      Tone.accent => (T.accentSoft, T.accentInk),
      Tone.dark => (T.ink, Colors.white),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg ?? b, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: f), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: T.body, fontSize: 12, fontWeight: FontWeight.w600, color: f),
            ),
          ),
        ],
      ),
    );
  }
}

class Banner2 extends StatelessWidget {
  final String text;
  final Tone tone;
  final IconData? icon;
  final Widget? trailing;
  const Banner2(this.text, {super.key, this.tone = Tone.ok, this.icon, this.trailing});
  @override
  Widget build(BuildContext context) {
    final (b, f) = switch (tone) {
      Tone.ok => (T.okSoft, T.okInk),
      Tone.warn => (T.warnSoft, T.warnInk),
      _ => (T.accentSoft, T.accentInk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: b, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 20, color: f), const SizedBox(width: 10)],
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontFamily: T.body, fontSize: 13, fontWeight: FontWeight.w500, color: f, height: 1.4),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class FCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final VoidCallback? onTap;
  final double radius;
  final BoxBorder? border;
  const FCard({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color = T.card, this.onTap, this.radius = T.radius, this.border});
  @override
  Widget build(BuildContext context) {
    final inner = Padding(padding: padding, child: child);
    return Container(
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius), border: border),
      child: onTap == null
          ? inner
          : Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(radius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onTap, child: inner),
            ),
    );
  }
}

class FSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;
  const FSwitch({super.key, required this.value, required this.onChanged, required this.label});
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    toggled: value,
    child: GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 50,
        height: 30,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: value ? T.accent : const Color(0xFFCFCFD6), borderRadius: BorderRadius.circular(15)),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 150),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 24,
            height: 24,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 3, offset: Offset(0, 1))],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Segmented control.
class Seg extends StatelessWidget {
  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;
  const Seg({super.key, required this.options, required this.index, required this.onChanged});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(color: const Color(0xFFE8E8EC), borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        for (var i = 0; i < options.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == index ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: i == index ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))] : null,
                ),
                child: Text(
                  options[i],
                  style: TextStyle(
                    fontFamily: T.body,
                    fontSize: 13,
                    fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                    color: i == index ? T.ink : T.greyPillInk,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class Swatch extends StatelessWidget {
  final String hex;
  final double size;
  const Swatch(this.hex, {super.key, this.size = 22});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: hexColor(hex),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
      boxShadow: const [BoxShadow(color: Color(0xFFDADAE0), spreadRadius: 1)],
    ),
  );
}

class Swatches extends StatelessWidget {
  final List<String> hexes;
  final double size;
  const Swatches(this.hexes, {super.key, this.size = 22});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size + (hexes.length - 1) * (size - 6),
    height: size,
    child: Stack(
      children: [
        for (var i = 0; i < hexes.length; i++)
          Positioned(
            left: i * (size - 6),
            child: Swatch(hexes[i], size: size),
          ),
      ],
    ),
  );
}

class ProgressBar extends StatelessWidget {
  final double value;
  const ProgressBar(this.value, {super.key});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: LinearProgressIndicator(value: value, minHeight: 6, backgroundColor: const Color(0xFFE8E8EC), color: T.accent),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String? title;
  final String text;
  final Widget? action;
  const EmptyState({super.key, required this.icon, this.title, required this.text, this.action});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
    child: Column(
      children: [
        Icon(icon, size: 40, color: T.muted),
        const SizedBox(height: 10),
        if (title != null) ...[Text(title!, style: T.h3, textAlign: TextAlign.center), const SizedBox(height: 8)],
        Text(text, style: T.smallMuted, textAlign: TextAlign.center),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ],
    ),
  );
}

/// Tile with a soft background (garment / product art in the middle).
class Tile extends StatelessWidget {
  final double? width, height;
  final Color color;
  final Widget child;
  final double radius;
  final List<Widget> overlays;
  final VoidCallback? onTap;
  final BoxBorder? border;
  const Tile({
    super.key,
    this.width,
    this.height,
    required this.color,
    required this.child,
    this.radius = 22,
    this.overlays = const [],
    this.onTap,
    this.border,
  });
  @override
  Widget build(BuildContext context) {
    final body = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius), border: border),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(child: child),
          ...overlays,
        ],
      ),
    );
    if (onTap == null) return body;
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: body);
  }
}

/// Checkerboard behind transparent cutouts.
class Checker extends StatelessWidget {
  final Widget child;
  final double radius;
  const Checker({super.key, required this.child, this.radius = 14});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: CustomPaint(painter: _CheckerPainter(), child: child),
  );
}

class _CheckerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final p = Paint()..color = const Color(0xFFE6E6EB);
    const s = 10.0;
    for (var y = 0.0; y < size.height; y += s) {
      for (var x = ((y / s).round() % 2) * s; x < size.width; x += 2 * s) {
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Bottom action bar (sticks above the home indicator).
class ActionBar extends StatelessWidget {
  final List<Widget> children;
  final bool column;
  const ActionBar({super.key, required this.children, this.column = false});
  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: T.card,
      border: Border(top: BorderSide(color: Color(0xFFE6E6EB))),
    ),
    padding: EdgeInsets.fromLTRB(20, 12, 20, 18 + MediaQuery.of(context).padding.bottom),
    child: column
        ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: _gap(children, 8, true))
        : Row(children: _gap(children, 10, false)),
  );
  List<Widget> _gap(List<Widget> c, double g, bool v) {
    final out = <Widget>[];
    for (var i = 0; i < c.length; i++) {
      if (i > 0) out.add(SizedBox(width: v ? 0 : g, height: v ? g : 0));
      out.add(c[i]);
    }
    return out;
  }
}

/// Grouped list rows (settings, profile).
class ListGroup extends StatelessWidget {
  final List<Widget> rows;
  const ListGroup(this.rows, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: T.card, borderRadius: BorderRadius.circular(20)),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[if (i > 0) const Divider(height: 1, thickness: 1, color: Color(0xFFE6E6EB)), rows[i]],
      ],
    ),
  );
}

class ListRow extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color;
  final bool chevron;
  const ListRow({super.key, this.icon, required this.title, this.subtitle, this.trailing, this.onTap, this.color, this.chevron = false});
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 54),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 22, color: color ?? T.ink), const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontFamily: T.body, fontSize: 15, fontWeight: FontWeight.w500, color: color ?? T.ink),
                  ),
                  if (subtitle != null) Text(subtitle!, style: T.tinyMuted, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            if (trailing != null) trailing!,
            if (chevron) const Icon(I.chevron, color: Color(0xFF8E8E99)),
          ],
        ),
      ),
    ),
  );
}

class FieldLabel extends StatelessWidget {
  final String text;
  const FieldLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontFamily: T.body, fontSize: 12, fontWeight: FontWeight.w600, color: T.muted),
    ),
  );
}

/// Dropdown styled like the text inputs.
class Select<V> extends StatelessWidget {
  final V value;
  final List<V> values;
  final String Function(V) label;
  final ValueChanged<V> onChanged;
  final String? semantic;
  const Select({super.key, required this.value, required this.values, required this.label, required this.onChanged, this.semantic});
  @override
  Widget build(BuildContext context) => Container(
    height: 46,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: T.card,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFDADAE0)),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<V>(
        value: values.contains(value) ? value : values.first,
        isExpanded: true,
        borderRadius: BorderRadius.circular(14),
        style: const TextStyle(fontFamily: T.body, fontSize: 15, color: T.ink),
        items: [for (final v in values) DropdownMenuItem(value: v, child: Text(label(v)))],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    ),
  );
}

Future<R?> showFSheet<R>(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet<R>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
  builder: (c) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
    child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 24), child: builder(c)),
  ),
);

Future<bool> confirm(BuildContext context, String title, String body, {String ok = 'Delete'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: T.card,
      title: Text(title, style: T.h2.copyWith(fontSize: 20)),
      content: Text(body, style: T.small),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(
            ok,
            style: const TextStyle(color: T.danger, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Screen scaffold with the standard padding and optional bottom bar.
class Screen extends StatelessWidget {
  final List<Widget> children;
  final Color bg;
  final Widget? bottom;
  final Widget? fab;
  final EdgeInsets padding;
  final double gap;
  final ScrollController? controller;
  final Future<void> Function()? onRefresh;
  const Screen({
    super.key,
    this.onRefresh,
    required this.children,
    this.bg = T.bg,
    this.bottom,
    this.fab,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 32),
    this.gap = 16,
    this.controller,
  });
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: bg,
      floatingActionButton: fab == null
          ? null
          : Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              child: fab,
            ),
      bottomNavigationBar: bottom,
      body: SafeArea(
        bottom: false,
        child: _refresh(
          ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            controller: controller,
            padding: padding.copyWith(bottom: padding.bottom + MediaQuery.paddingOf(context).bottom),
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
            ],
          ),
        ),
      ),
    ),
  );
  Widget _refresh(Widget list) => onRefresh == null ? list : RefreshIndicator(color: T.accent, onRefresh: onRefresh!, child: list);
}

class BackBtn extends StatelessWidget {
  final bool glass;
  final IconData icon;
  final String label;
  const BackBtn({super.key, this.glass = false, this.icon = I.back, this.label = 'Back'});
  @override
  Widget build(BuildContext context) => IconBtn(icon, label: label, glass: glass, onTap: () => Navigator.of(context).maybePop());
}

/// Horizontal scroller with gaps.
class HScroll extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  final EdgeInsets padding;
  const HScroll({super.key, required this.children, this.gap = 8, this.padding = EdgeInsets.zero});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: padding,
    child: Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(width: gap), children[i]],
      ],
    ),
  );
}

/// Two-column grid that sizes rows to their content (no fixed aspect ratio).
class Grid2 extends StatelessWidget {
  final List<Widget> children;
  final double gap, rowGap;
  const Grid2({super.key, required this.children, this.gap = 12, this.rowGap = 16});
  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      if (i > 0) rows.add(SizedBox(height: rowGap));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: children[i]),
            SizedBox(width: gap),
            Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

/// Rows of a two-column grid as separate list children, so long lists build only what is on screen.
List<Widget> grid2Rows(List<Widget> children, {double gap = 12, double rowGap = 16}) => [
  for (var i = 0; i < children.length; i += 2)
    Padding(
      padding: EdgeInsets.only(top: i == 0 ? 0 : rowGap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: children[i]),
          SizedBox(width: gap),
          Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
        ],
      ),
    ),
];

String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';
