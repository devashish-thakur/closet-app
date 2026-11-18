import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart' show categoryFrom;
import 'nav.dart';
import 'screens/closet.dart';
import 'screens/compare.dart';
import 'screens/import.dart';
import 'screens/item.dart';
import 'screens/onboarding.dart';
import 'screens/outfits.dart';
import 'screens/profile.dart';
import 'screens/shop.dart';
import 'screens/trip.dart';
import 'share_in.dart';
import 'screens/tryon.dart';
import 'store/app_store.dart';
import 'tryon/recheck.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

void main() {
  // the web build is an app, not a site: keep page names out of the address bar, so a reload
  // (or a fresh visit) always starts at the closet
  setUrlStrategy(null);
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent));
  // In release builds a broken screen shows a calm card instead of a grey box.
  if (kReleaseMode) ErrorWidget.builder = (details) => const _ScreenError();
  LicenseRegistry.addLicense(_extraLicences);
  final store = AppStore();
  store.load().then((_) {
    importQueue.attach(store);
    // straight-photo verdicts kept from before the check changed
    unawaited(recheckStraight(store));
  });
  runApp(FittedApp(store: store));
  listenForShares(store);
}

class FittedApp extends StatefulWidget {
  final AppStore store;
  const FittedApp({super.key, required this.store});
  @override
  State<FittedApp> createState() => _FittedAppState();
}

class _FittedAppState extends State<FittedApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // the phone may have closed the app while the store was open: ask on the next start too
    widget.store.addListener(_firstLoad);
    widget.store.addListener(_themeCheck);
  }

  String _day = todayISO();

  /// Light, dark or the phone's choice (Settings → Appearance).
  void _themeCheck() {
    final mode = widget.store.setting<String>('appearance', 'light');
    final want = mode == 'dark' || (mode == 'system' && WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark);
    if (want == T.dark) return;
    T.dark = want;
    SystemChrome.setSystemUIOverlayStyle(want ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark);
    if (!mounted) return;
    setState(() {});
    // the colour tokens are plain values, so every widget is rebuilt (state and place are kept)
    void again(Element e) {
      e.markNeedsBuild();
      e.visitChildren(again);
    }

    (context as Element).visitChildren(again);
  }

  @override
  void didChangePlatformBrightness() => _themeCheck();

  void _firstLoad() {
    if (!widget.store.loaded) return;
    widget.store.removeListener(_firstLoad);
    WidgetsBinding.instance.addPostFrameCallback((_) => _askIfBought());
  }

  void _askIfBought() {
    final p = widget.store.pendingPurchase;
    if (p == null) return;
    final age = DateTime.now().millisecondsSinceEpoch - p.at;
    if (age > const Duration(days: 3).inMilliseconds) {
      widget.store.pendingPurchase = null; // too old to ask about
      return;
    }
    if (age < 4000 || !widget.store.onboarded) return;
    final ctx = navigatorKey.currentContext;
    if (ctx != null) showBought(ctx);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(_firstLoad);
    widget.store.removeListener(_themeCheck);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) widget.store.flush();
    // Back from a store after tapping Buy: ask whether they bought it.
    if (state == AppLifecycleState.resumed) {
      _askIfBought();
      // a new day since the app was last open: fresh picks, wear counts and forecast
      if (todayISO() != _day) {
        _day = todayISO();
        widget.store.newDay(); // straight away; the forecast follows when it arrives
        widget.store.refreshWeather(force: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      store: widget.store,
      child: MaterialApp(
        title: 'Fitted',
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        navigatorObservers: [ToastObserver()],
        theme: T.theme(),
        home: const _Root(),
        onGenerateRoute: onRoute,
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (!s.loaded) return const _Splash();
    return s.onboarded ? const HomeShell() : const Welcome();
  }
}

Route<dynamic>? onRoute(RouteSettings settings) {
  final uri = Uri.parse(settings.name ?? '/');
  final seg = uri.pathSegments;
  final q = uri.queryParameters;
  List<String> ids() => (q['ids'] ?? '').split(',').where((s) => s.isNotEmpty).toList();
  Widget? page;
  if (seg.isEmpty) {
    page = const _Root();
  } else {
    switch (seg[0]) {
      case 'home':
        page = const HomeShell();
      case 'welcome':
        page = const Welcome();
      case 'setup':
        page = Setup(next: q['next'] ?? 'import');
      case 'search':
        page = const SearchScreen();
      case 'import':
        page = ImportPhotos(autoPick: q['pick'] == '1');
      case 'scan':
        page = const ScanScreen();
      case 'item':
        if (seg.length >= 2) page = seg.length >= 3 && seg[2] == 'edit' ? EditItem(id: seg[1], focus: q['focus']) : ItemDetail(id: seg[1]);
      case 'why':
        page = WhyScreen(ids: ids());
      case 'builder':
        page = BuilderScreen(withId: q['with']);
      case 'look':
        page = ShopLook(ids: ids());
      case 'looks':
        page = seg.length >= 2 ? LookScreen(id: seg[1]) : AddLookScreen(
                link: q['link'],
                title: q['name'],
                tryOn: q['try'] == '1',
                only: q['cat'] == null ? null : categoryFrom(q['cat']!),
                style: q['style'],
              );
      case 'tryon':
        page = TryOnScreen(ids: ids(), lookId: q['look']);
      case 'compare':
        List<String> list(String k) => (q[k] ?? '').split(',').where((s) => s.isNotEmpty).toList();
        page = CompareScreen(a: list('a'), b: list('b'));
      case 'product':
        if (seg.length >= 2) page = ProductPage(id: seg[1]);
      case 'leaving':
        if (seg.length >= 3) page = Handoff(id: seg[1], offer: int.tryParse(seg[2]) ?? 0, size: q['size'] ?? '');
      case 'trip':
        page = const TripScreen();
      case 'wishlist':
        page = const WishlistScreen();
      case 'notifications':
        page = const NotificationsScreen();
      case 'settings':
        page = const SettingsScreen();
    }
  }
  if (page == null) return null;
  final p = page;
  return MaterialPageRoute(settings: settings, builder: (_) => p);
}

/// Bottom tabs: Closet, Outfits, Shop, Profile.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: shellTab,
      builder: (context, tab, _) => Scaffold(
        backgroundColor: T.bg,
        body: Stack(
          children: [
            // inactive tabs are kept (scroll position, state) but hidden; the incoming one fades in
            for (final (i, w) in const [ClosetTab(), OutfitsTab(), DiscoverTab(), ProfileTab()].indexed)
              Offstage(
                offstage: i != tab,
                child: TickerMode(
                  enabled: i == tab,
                  child: _TabFade(active: i == tab, child: w),
                ),
              ),
          ],
        ),
        bottomNavigationBar: _TabBar(tab: tab),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  final int tab;
  const _TabBar({required this.tab});
  @override
  Widget build(BuildContext context) {
    const tabs = [(I.hanger, 'Closet'), (I.layers, 'Outfits'), (I.bag, 'Shop'), (I.user, 'Profile')];
    final store = context.store;
    final seen = store.setting<List<String>>('notifSeen', []);
    final unread = notificationsFor(store).where((n) => !seen.contains(n.id)).length;
    return Container(
      decoration: BoxDecoration(
        color: T.tabBar,
        border: Border(top: BorderSide(color: T.divider)),
      ),
      padding: EdgeInsets.only(top: 10, bottom: 12 + MediaQuery.of(context).padding.bottom),
      child: Center(
        heightFactor: 1,
        // tablets: the tabs stay together in the middle
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == tab,
                    button: true,
                    label: tabs[i].$2,
                    child: InkWell(
                      onTap: () {
                        if (shellTab.value != i) Haptics.tap();
                        shellTab.value = i;
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(tabs[i].$1, size: 24, color: i == tab ? T.accent : T.muted),
                                if (i == 3 && unread > 0)
                                  Positioned(
                                    right: -3,
                                    top: -2,
                                    child: Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(
                                        color: T.heart,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: T.card, width: 1.5),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tabs[i].$2,
                              style: TextStyle(
                                fontFamily: T.body,
                                fontSize: 11,
                                fontWeight: i == tab ? FontWeight.w600 : FontWeight.w500,
                                color: i == tab ? T.accent : T.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => Scaffold(
    // same colour and mark as the phone's own launch screen, so nothing jumps when the app takes over
    backgroundColor: const Color(0xFF4F3BF0),
    body: Center(child: Image.asset('assets/splash_mark.png', width: 64, height: 64)),
  );
}

class _ScreenError extends StatelessWidget {
  const _ScreenError();
  @override
  Widget build(BuildContext context) => Material(
    color: T.bg,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sentiment_dissatisfied_outlined, size: 40, color: T.muted),
            const SizedBox(height: 12),
            Text('Something went wrong on this screen', textAlign: TextAlign.center, style: T.h3),
            const SizedBox(height: 6),
            Text('Your closet is safe. Go back and try again.', textAlign: TextAlign.center, style: T.smallMuted),
            const SizedBox(height: 16),
            Btn('Go back', onTap: () => navigatorKey.currentState?.maybePop()),
          ],
        ),
      ),
    ),
  );
}

class _TabFade extends StatefulWidget {
  final bool active;
  final Widget child;
  const _TabFade({required this.active, required this.child});
  @override
  State<_TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<_TabFade> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 200), value: 1);
  @override
  void didUpdateWidget(_TabFade old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) c.forward(from: 0);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: CurvedAnimation(parent: c, curve: Curves.easeOut),
    child: widget.child,
  );
}

/// Licences of the bundled fonts and models (packages register their own).
Stream<LicenseEntry> _extraLicences() async* {
  yield const LicenseEntryWithLineBreaks([
    'Inter',
    'Space Grotesk',
  ], 'SIL Open Font License 1.1. Inter: https://github.com/rsms/inter — Space Grotesk: https://github.com/floriankarsten/space-grotesk');
  yield const LicenseEntryWithLineBreaks(
    ['Garment parser (U2-Net cloth segmentation)'],
    'Model weights from https://github.com/levindabhi/cloth-segmentation (MIT License), as packaged by rembg (https://github.com/danielgatis/rembg, MIT License). Stored at half precision for phones.',
  );
  yield const LicenseEntryWithLineBreaks([
    'Person matte (IS-Net, DIS)',
  ], 'Model from https://github.com/xuebinqin/DIS (Apache License 2.0), as packaged by rembg (MIT License). Quantised to 8 bits for phones.');
  yield const LicenseEntryWithLineBreaks([
    'Body pose (MediaPipe Pose Landmarker, full)',
  ], 'Model from https://github.com/google-ai-edge/mediapipe (Apache License 2.0), converted from TensorFlow Lite to ONNX for the try-on.');
}
