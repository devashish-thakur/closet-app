// The one try-on pose, drawn: the camera's outline to stand in, and the picture shown before a
// photo is chosen (and when one is refused), so the pose is seen, not only read.
import 'package:material_ui/material_ui.dart';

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
