// "Which one?": two outfits on you, side by side.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models.dart';
import '../store/app_store.dart';
import '../tryon/scene.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class CompareScreen extends StatefulWidget {
  /// Closet item ids of each outfit.
  final List<String> a, b;
  const CompareScreen({super.key, required this.a, required this.b});
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  TryOnScene? sa, sb;
  bool failed = false;
  String? _builtFor;
  final _prepared = PieceCache();
  final shareKey = GlobalKey();

  @override
  void dispose() {
    sa?.dispose();
    sb?.dispose();
    _prepared.dispose();
    super.dispose();
  }

  List<TryPiece> _pieces(AppStore s, List<String> ids) => [
    for (final id in ids)
      if (s.item(id) case final it? when it.image != null) TryPiece.item(it, adjust: FitAdjust.of(s.settings, it.image!)),
  ];

  Future<void> _build(AppStore s, TryOnBody body, String tag) async {
    _builtFor = tag;
    final plain = s.setting<bool>('tryOnPlain', false);
    TryOnScene? a;
    try {
      // one after the other: the second reuses the garments the first prepared
      a = await buildTryOn(body, _pieces(s, widget.a), s.blob, plain: plain, cache: _prepared);
      if (!mounted || _builtFor != tag) return a.dispose();
      final b = await buildTryOn(body, _pieces(s, widget.b), s.blob, plain: plain, cache: _prepared);
      if (!mounted || _builtFor != tag) {
        a.dispose();
        return b.dispose();
      }
      final oldA = sa, oldB = sb, newA = a;
      a = null; // on screen now: not ours to let go of
      setState(() {
        sa = newA;
        sb = b;
        failed = false;
      });
      oldA?.dispose();
      oldB?.dispose();
    } catch (e) {
      a?.dispose(); // (the first picture, if only the second failed)
      debugPrint('Compare failed: $e');
      if (mounted && _builtFor == tag) setState(() => failed = true);
    }
  }

  /// Both pictures side by side, with A and B under them, as one PNG.
  Future<Uint8List> _sideBySide(TryOnScene a, TryOnScene b) async {
    const gap = 24.0, label = 64.0;
    final h = a.size.height;
    final wb = b.size.width * h / b.size.height; // the second at the first's height
    final w = a.size.width + gap + wb;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, w, h + label), Paint()..color = const Color(0xFFFFFFFF));
    c.drawImage(a.picture, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    c.drawImageRect(b.picture, Offset.zero & b.size, Rect.fromLTWH(a.size.width + gap, 0, wb, h), Paint()..filterQuality = FilterQuality.medium);
    for (final (text, x, width) in [('A', 0.0, a.size.width), ('B', a.size.width + gap, wb)]) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: const TextStyle(fontFamily: T.display, fontSize: 36, fontWeight: FontWeight.w700, color: Color(0xFF111114))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(x + (width - tp.width) / 2, h + (label - tp.height) / 2));
    }
    final img = await rec.endRecording().toImage(w.round(), (h + label).round());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }

  Future<void> _share() async {
    final a = sa, b = sb;
    if (a == null || b == null) return;
    try {
      final anchor = shareAnchor(context, shareKey);
      final png = await _sideBySide(a, b);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: 'fitted-which-one.png')],
          text: 'A or B? — tried on with Fitted',
          sharePositionOrigin: anchor,
        ),
      );
    } catch (_) {
      if (mounted) context.toast('Could not share the pictures');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final body = s.tryOnBody;
    final header = Row(
      children: [
        const BackBtn(),
        const SizedBox(width: 12),
        Expanded(child: Text('Which one?', style: T.h2)),
      ],
    );
    if (body == null) {
      return Screen(
        children: [
          header,
          EmptyState(
            icon: Icons.accessibility_new_rounded,
            title: 'Take your try-on photo first',
            text: 'One photo of you, head to feet. Then any two outfits can be seen side by side.',
            action: Btn('Take it', onTap: () => context.go('/tryon?ids=${widget.a.join(',')}')),
          ),
        ],
      );
    }
    final plain = s.setting<bool>('tryOnPlain', false);
    final tag = '${body.photo}|${body.clothes}|$plain|${widget.a.join(',')}|${widget.b.join(',')}|${s.settings['tryOnAdjust']}';
    if (tag != _builtFor) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && tag != _builtFor) _build(s, body, tag);
      });
    }
    String names(List<String> ids) => ids.map((id) => s.item(id)?.name).whereType<String>().join(' · ');
    Widget side(String letter, TryOnScene? scene, List<String> ids) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Pressable(
            onTap: () => context.go('/tryon?ids=${ids.join(',')}'),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: body.w / body.h,
                child: Container(
                  color: T.fill,
                  child: scene == null
                      ? Center(
                          child: failed
                              ? Icon(I.info, color: T.muted)
                              : SizedBox(width: 26, height: 26, child: CircularProgressIndicator(color: T.accent, strokeWidth: 3)),
                        )
                      : Semantics(
                          image: true,
                          // (only what is drawn: a piece the try-on left out is not named)
                          label: 'Outfit $letter on you: ${ids.map(s.item).whereType<Item>().where((it) => scene.shown.any((p) => p.image == it.image)).map((it) => it.name).join(', ')}',
                          child: CustomPaint(painter: TryOnPainter(scene)),
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(letter, style: T.d(20), textAlign: TextAlign.center),
          Text(names(ids), style: T.tinyMuted, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
    return Screen(
      bottom: ActionBar(
        children: [
          Expanded(
            child: Btn('Share A or B', key: shareKey, block: true, icon: Icons.ios_share_rounded, onTap: sa != null && sb != null ? _share : null),
          ),
        ],
      ),
      children: [
        header,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [side('A', sa, widget.a), const SizedBox(width: 12), side('B', sb, widget.b)],
        ),
        Text('Tap a picture to see it bigger. Share both to ask friends which one.', style: T.tinyMuted, textAlign: TextAlign.center),
      ],
    );
  }
}
