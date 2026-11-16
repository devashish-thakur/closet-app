import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'nav.dart';
import 'screens/closet.dart';
import 'screens/import.dart';
import 'screens/item.dart';
import 'screens/onboarding.dart';
import 'screens/outfits.dart';
import 'screens/profile.dart';
import 'screens/shop.dart';
import 'store/app_store.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent));
  final store = AppStore()..load();
  runApp(FittedApp(store: store));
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) widget.store.flush();
    if (state != AppLifecycleState.resumed) return;
    // Back from a store after tapping Buy: ask whether they bought it.
    final p = widget.store.pendingPurchase;
    if (p != null && DateTime.now().millisecondsSinceEpoch - p.at > 4000) {
      final ctx = navigatorKey.currentContext;
      if (ctx != null) showBought(ctx);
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
    if (!s.loaded) return const Scaffold(backgroundColor: T.bg);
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
        page = const ImportPhotos();
      case 'scan':
        page = const ScanScreen();
      case 'item':
        if (seg.length >= 2) page = seg.length >= 3 && seg[2] == 'edit' ? EditItem(id: seg[1]) : ItemDetail(id: seg[1]);
      case 'why':
        page = WhyScreen(ids: ids());
      case 'builder':
        page = BuilderScreen(withId: q['with']);
      case 'look':
        page = ShopLook(ids: ids());
      case 'product':
        if (seg.length >= 2) page = ProductPage(id: seg[1]);
      case 'leaving':
        if (seg.length >= 3) page = Handoff(id: seg[1], offer: int.tryParse(seg[2]) ?? 0, size: q['size'] ?? '');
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
        extendBody: true,
        body: IndexedStack(index: tab, children: const [ClosetTab(), OutfitsTab(), DiscoverTab(), ProfileTab()]),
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
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 22 + MediaQuery.paddingOf(context).bottom * 0.5),
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: T.ink,
          borderRadius: BorderRadius.circular(34),
          boxShadow: const [BoxShadow(color: Color(0x471A1714), blurRadius: 30, offset: Offset(0, 12))],
        ),
        child: Row(children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: Semantics(
                selected: i == tab,
                button: true,
                label: tabs[i].$2,
                child: InkWell(
                  borderRadius: BorderRadius.circular(28),
                  onTap: () => shellTab.value = i,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(tabs[i].$1, size: 22, color: i == tab ? T.card : T.card.withValues(alpha: 0.6)),
                    const SizedBox(height: 3),
                    Text(tabs[i].$2,
                        style: TextStyle(
                            fontFamily: T.body,
                            fontSize: 10,
                            letterSpacing: 0.2,
                            fontWeight: i == tab ? FontWeight.w600 : FontWeight.w500,
                            color: i == tab ? T.card : T.card.withValues(alpha: 0.6))),
                    const SizedBox(height: 3),
                    Container(width: 4, height: 4, decoration: BoxDecoration(shape: BoxShape.circle, color: i == tab ? T.accentOnDark : Colors.transparent)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
