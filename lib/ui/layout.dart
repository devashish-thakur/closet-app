// Screen scaffold, sheets, dialogs, scrollers and grids.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

class Screen extends StatelessWidget {
  final List<Widget> children;
  final Color? bg;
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
    this.bg,
    this.bottom,
    this.fab,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 32),
    this.gap = 16,
    this.controller,
  });
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: T.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: bg ?? T.bg,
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
            // on tablets the content stays a comfortable column in the middle (scrolling works anywhere)
            padding: _centred(context, padding).copyWith(bottom: padding.bottom + MediaQuery.paddingOf(context).bottom),
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
            ],
          ),
        ),
      ),
    ),
  );

  /// Widest the content gets on a tablet.
  static const maxContentWidth = 640.0;

  static EdgeInsets _centred(BuildContext context, EdgeInsets p) {
    // (the width inside the safe area: notches in landscape take some)
    final mq = MediaQuery.of(context);
    final extra = (mq.size.width - mq.padding.horizontal - maxContentWidth - p.horizontal) / 2;
    return extra <= 0 ? p : p.copyWith(left: p.left + extra, right: p.right + extra);
  }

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
