// Buttons, chips, pills, cards, switches and other small controls.
import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

// ------------------------------------------------------------------ controls
enum BtnKind { ink, accent, ghost, link, danger, done }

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
      BtnKind.ink => (T.primary, T.onPrimary, Colors.transparent),
      BtnKind.accent => (T.accent, Colors.white, Colors.transparent),
      BtnKind.ghost => (T.card, T.ink, T.border),
      BtnKind.link => (Colors.transparent, color ?? T.accent, Colors.transparent),
      BtnKind.danger => (T.card, T.danger, T.dangerLine),
      BtnKind.done => (T.okSoft, T.okInk, Colors.transparent),
    };
    final h = kind == BtnKind.link ? 44.0 : (small ? 40.0 : 54.0);
    final r = small ? 14.0 : 18.0;
    final child = Row(
      mainAxisSize: block ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: small ? 17 : 19, color: fg), if (label.isNotEmpty) const SizedBox(width: 8)],
        if (label.isNotEmpty)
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
      opacity: onTap == null && kind != BtnKind.done ? 0.45 : 1,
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
            padding: EdgeInsets.symmetric(horizontal: kind == BtnKind.link || label.isEmpty ? 8 : (small ? 14 : 20)),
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
        color: bg ?? (glass ? T.card.withValues(alpha: 0.9) : T.card),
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
    final bg = on ? (soft ? T.accentSoft : T.primary) : T.card;
    final fg = on ? (soft ? T.accentInk : T.onPrimary) : T.ink;
    final bd = on ? (soft ? T.accentSoft : T.primary) : T.border;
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
      Tone.dark => (T.inverse, Colors.white),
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
          ?trailing,
        ],
      ),
    );
  }
}

class FCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;
  final double radius;
  final BoxBorder? border;
  const FCard({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color, this.onTap, this.radius = T.radius, this.border});
  @override
  Widget build(BuildContext context) {
    final inner = Padding(padding: padding, child: child);
    return Container(
      decoration: BoxDecoration(color: color ?? T.card, borderRadius: BorderRadius.circular(radius), border: border),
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
        decoration: BoxDecoration(color: value ? T.accent : T.borderStrong, borderRadius: BorderRadius.circular(15)),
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
    decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(14)),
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
                  color: i == index ? T.card : Colors.transparent,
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
      border: Border.all(color: T.card, width: 2),
      boxShadow: [BoxShadow(color: T.border, spreadRadius: 1)],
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
    child: LinearProgressIndicator(value: value, minHeight: 6, backgroundColor: T.fill, color: T.accent),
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
    canvas.drawRect(Offset.zero & size, Paint()..color = T.card);
    final p = Paint()..color = T.divider;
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
    decoration: BoxDecoration(
      color: T.card,
      border: Border(top: BorderSide(color: T.divider)),
    ),
    padding: EdgeInsets.fromLTRB(20, 12, 20, 18 + MediaQuery.of(context).padding.bottom),
    // on tablets the buttons line up with the content column above
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: column
            ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: _gap(children, 8, true))
            : Row(children: _gap(children, 10, false)),
      ),
    ),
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
        for (var i = 0; i < rows.length; i++) ...[if (i > 0) Divider(height: 1, thickness: 1, color: T.divider), rows[i]],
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
            ?trailing,
            if (chevron) Icon(I.chevron, color: T.hint),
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
      style: TextStyle(fontFamily: T.body, fontSize: 12, fontWeight: FontWeight.w600, color: T.muted),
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
      border: Border.all(color: T.border),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<V>(
        value: values.contains(value) ? value : values.first,
        isExpanded: true,
        borderRadius: BorderRadius.circular(14),
        style: TextStyle(fontFamily: T.body, fontSize: 15, color: T.ink),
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
            style: TextStyle(color: T.danger, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Screen scaffold with the standard padding and optional bottom bar.
