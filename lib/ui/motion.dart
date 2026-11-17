// Motion and feel: press feedback, staggered entrances, loading shimmer, haptics.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Light haptics for the moments that matter (selection, success).
class Haptics {
  static void tap() => HapticFeedback.selectionClick();
  static void success() => HapticFeedback.mediumImpact();
}

/// Shrinks a little while pressed, with a selection tick on tap.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final double scale;
  final bool haptic;

  /// For screen readers: what it is (when the child's text doesn't say) and whether it is the chosen one.
  final String? label;
  final bool? selected;
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.97, this.haptic = true, this.label, this.selected});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool down = false;
  void _set(bool v) {
    if (widget.onTap != null && down != v) setState(() => down = v);
  }

  @override
  Widget build(BuildContext context) {
    final g = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) Haptics.tap();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              Haptics.success();
              widget.onLongPress!();
            },
      child: AnimatedScale(scale: down ? widget.scale : 1, duration: const Duration(milliseconds: 120), curve: Curves.easeOut, child: widget.child),
    );
    if (widget.onTap == null && widget.label == null) return g;
    return Semantics(button: widget.onTap != null, label: widget.label, selected: widget.selected, child: g);
  }
}

/// Fades and lifts its child in, optionally after a staggered delay.
class FadeIn extends StatefulWidget {
  final Widget child;
  final int index;
  final double dy;
  const FadeIn({super.key, required this.child, this.index = 0, this.dy = 14});
  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final Animation<double> a = CurvedAnimation(parent: c, curve: Curves.easeOutCubic);
  @override
  void initState() {
    super.initState();
    final delay = Duration(milliseconds: 40 * widget.index.clamp(0, 10));
    Future.delayed(delay, () {
      if (mounted) c.forward();
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: a,
    builder: (context, child) => Opacity(
      opacity: a.value,
      child: Transform.translate(offset: Offset(0, widget.dy * (1 - a.value)), child: child),
    ),
    child: widget.child,
  );
}

/// Soft moving highlight over a placeholder shape while something loads.
class Shimmer extends StatefulWidget {
  final double? width, height;
  final double radius;
  const Shimmer({super.key, this.width, this.height, this.radius = 14});
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) => Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        gradient: LinearGradient(
          begin: Alignment(-1.5 + 3 * c.value, 0),
          end: Alignment(-0.5 + 3 * c.value, 0),
          colors: const [Color(0x14000000), Color(0x0A000000), Color(0x14000000)],
        ),
      ),
    ),
  );
}
