// Shared UI: store access, icons, colour helpers; the rest lives in art.dart, controls.dart and layout.dart.

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/colors.dart';
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import 'motion.dart';
import 'theme.dart';

export 'art.dart';
export 'controls.dart';
export 'layout.dart';
export 'motion.dart';

// ------------------------------------------------------------------ store access
class AppScope extends InheritedNotifier<AppStore> {
  const AppScope({super.key, required AppStore store, required super.child}) : super(notifier: store);
  static AppStore watch(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppStore read(BuildContext c) => (c.getElementForInheritedWidgetOfExactType<AppScope>()!.widget as AppScope).notifier!;
}

/// When the last toast went up; a toast that has been showing a while is cleared when a new page opens,
/// so it never sits over that page's buttons.
DateTime _toastAt = DateTime(0);

class ToastObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final ctx = navigator?.context;
    if (route is! PageRoute || ctx == null) return;
    if (DateTime.now().difference(_toastAt) < const Duration(milliseconds: 800)) return; // just raised for this move
    ScaffoldMessenger.maybeOf(ctx)?.hideCurrentSnackBar();
  }
}

extension StoreX on BuildContext {
  AppStore get store => AppScope.watch(this);
  AppStore get storeRead => AppScope.read(this);
  void go(String route) => Navigator.of(this).pushNamed(route);

  /// A short message; with [undo] it gets an Undo button. [onGone] runs when it closes without Undo.
  /// It goes up on the next frame, so a page closed or opened right after the call is settled first:
  /// on the home tabs it then clears their floating "+" button, elsewhere it sits on the bottom bar.
  void toast(String msg, {VoidCallback? undo, VoidCallback? onGone}) {
    final m = ScaffoldMessenger.maybeOf(this);
    if (m == null) {
      onGone?.call();
      return;
    }
    _toastAt = DateTime.now();
    Haptics.success();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!m.mounted) return onGone?.call();
      final home = !(navigatorKey.currentState?.canPop() ?? false);
      // a phone-width toast in the middle of a tablet
      final w = MediaQuery.maybeSizeOf(m.context)?.width ?? 400;
      final side = w > 632 ? (w - 600) / 2 : 16.0;
      m.hideCurrentSnackBar();
      final c = m.showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: Duration(milliseconds: undo != null ? 5000 : 2600),
          margin: EdgeInsets.fromLTRB(side, 0, side, home ? 84 : 12),
          action: undo == null ? null : SnackBarAction(label: 'Undo', textColor: const Color(0xFFB9AEFF), onPressed: undo),
        ),
      );
      if (onGone != null) {
        c.closed.then((r) {
          if (r != SnackBarClosedReason.action) onGone();
        });
      }
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}

/// Where an iPad's share popover points from (iPads require one; phones ignore it).
Rect shareAnchor(BuildContext context, [GlobalKey? from]) {
  final box = from?.currentContext?.findRenderObject();
  if (box is RenderBox && box.hasSize) return box.localToGlobal(Offset.zero) & box.size;
  final size = MediaQuery.sizeOf(context);
  return Rect.fromCenter(center: Offset(size.width / 2, size.height / 3), width: 1, height: 1);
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
  // on dark, a tile with a hint of the colour — lifted for dark clothes so they stay visible
  if (T.dark) {
    final lum = (0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]) / 255;
    final base = lum < 0.3 ? 70 : 34;
    return Color.fromARGB(255, m(c[0], base), m(c[1], base), m(c[2], base + 6));
  }
  return Color.fromARGB(255, m(c[0], 244), m(c[1], 242), m(c[2], 240));
}

Color tileBg(Item? item, [String? hex]) => tint(hex ?? (item != null && item.colours.isNotEmpty ? item.colours.first.hex : '#d0d0d6'));

String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';
