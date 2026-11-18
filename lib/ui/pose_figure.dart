// The one try-on pose, drawn: the camera's outline to stand in, and the picture shown before a
// photo is chosen (and when one is refused), so the pose is seen, not only read. And which
// garment photos can be tried on.
import 'package:material_ui/material_ui.dart';

import '../models.dart' show Category;
import 'art.dart' show Silhouette;
import 'theme.dart';

/// A standing figure: head, shoulders, arms straight and a little out, legs straight, feet a
/// little apart (the pose `tryOnPoseProblem` accepts). Centred, 0.42 wide for 1.0 tall.
class PoseFigurePainter extends CustomPainter {
  final Color color;

  /// Line width; a darker line under it keeps it visible on a photo or a camera feed.
  final double stroke;
  final bool shade;
  PoseFigurePainter(this.color, {this.stroke = 3, this.shade = true});

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height, w = h * 0.42 > size.width * 0.9 ? size.width * 0.9 : h * 0.42;
    final ox = (size.width - w) / 2, k = w / 0.42;
    Offset p(double x, double y) => Offset(ox + (x + 0.21) * k, y * k);
    Paint pen(Color c, double width) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const pts = [
      // left side, from the neck down the arm and back up to the armpit
      (-0.035, 0.155), (-0.12, 0.185), (-0.185, 0.47), (-0.145, 0.475), (-0.085, 0.26),
      // down the side, the leg, across the foot, up the inside leg
      (-0.085, 0.5), (-0.09, 0.97), (-0.03, 0.97), (0.0, 0.56),
      // and the right side, mirrored
      (0.03, 0.97), (0.09, 0.97), (0.085, 0.5), (0.085, 0.26), (0.145, 0.475), (0.185, 0.47), (0.12, 0.185), (0.035, 0.155),
    ];
    final body = Path()..moveTo(p(pts[0].$1, pts[0].$2).dx, p(pts[0].$1, pts[0].$2).dy);
    for (final (x, y) in pts.skip(1)) {
      final q = p(x, y);
      body.lineTo(q.dx, q.dy);
    }
    final head = Rect.fromCenter(center: p(0, 0.085), width: 0.11 * k, height: 0.14 * k);
    for (final paint in [if (shade) pen(const Color(0x55000000), stroke * 2), pen(color.withValues(alpha: 0.9), stroke)]) {
      canvas.drawPath(body, paint);
      canvas.drawOval(head, paint);
    }
  }

  @override
  bool shouldRepaint(PoseFigurePainter old) => old.color != color || old.stroke != stroke || old.shade != shade;
}

/// The try-on pose as a small picture, [height] tall.
class PoseFigure extends StatelessWidget {
  final double height;
  final Color color;
  const PoseFigure({super.key, required this.color, this.height = 120});

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'The try-on pose: standing straight, facing the camera, arms straight and a little out, feet a little apart',
    child: SizedBox(
      height: height,
      width: height * 0.5,
      child: CustomPaint(painter: PoseFigurePainter(color, stroke: 2.5, shade: false)),
    ),
  );
}

/// Which garment photos can be tried on, drawn: a tee laid out straight (yes), one at an angle and
/// one folded (closet only). Shown where clothes are added.
class StraightPhotoGuide extends StatelessWidget {
  const StraightPhotoGuide({super.key});

  @override
  Widget build(BuildContext context) {
    Widget tile(Widget pic, String label, bool ok) => Expanded(
      child: Column(
        children: [
          SizedBox(height: 64, child: Center(child: pic)),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 15, color: ok ? T.okInk : T.warnInk),
              const SizedBox(width: 4),
              Flexible(child: Text(label, style: T.tinyMuted, textAlign: TextAlign.center)),
            ],
          ),
        ],
      ),
    );
    final hex = '#${(T.accent.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final tee = Silhouette(style: 'tee', category: Category.top, hex: hex, size: 58);
    return Semantics(
      container: true,
      label: 'A top laid out straight, sleeves out, can be tried on; one at an angle or folded goes in the closet only',
      child: ExcludeSemantics(
        child: Row(
          children: [
            tile(tee, 'Straight', true),
            tile(Transform.rotate(angle: 0.45, child: tee), 'At an angle', false),
            tile(CustomPaint(size: const Size(50, 44), painter: _FoldedPainter(T.accent)), 'Folded', false),
          ],
        ),
      ),
    );
  }
}

/// A shirt folded as shops stack it: a block with its collar on top.
class _FoldedPainter extends CustomPainter {
  final Color color;
  _FoldedPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final fill = Paint()..color = color;
    canvas.drawRRect(RRect.fromLTRBR(0, h * 0.18, w, h, const Radius.circular(3)), fill);
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.3, h * 0.2)
        ..lineTo(w * 0.36, 0)
        ..lineTo(w * 0.64, 0)
        ..lineTo(w * 0.7, h * 0.2)
        ..close(),
      fill,
    );
    // the collar's opening and the fold line
    final cut = Paint()
      ..color = const Color(0x55FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(w * 0.5, h * 0.02), Offset(w * 0.5, h * 0.55), cut);
    canvas.drawLine(Offset(w * 0.08, h * 0.62), Offset(w * 0.92, h * 0.62), cut);
  }

  @override
  bool shouldRepaint(_FoldedPainter old) => old.color != color;
}
