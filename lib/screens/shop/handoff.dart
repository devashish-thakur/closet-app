part of '../shop.dart';

// Leaving for a store, and "did you buy it?" when you come back.

class Handoff extends StatelessWidget {
  final String id, size;
  final int offer;
  const Handoff({super.key, required this.id, required this.offer, required this.size});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final c = s.catalog;
    final p = c?.product(id);
    if (c == null || p == null) {
      return const Screen(
        children: [
          Row(children: [BackBtn()]),
        ],
      );
    }
    final offers = [...p.offers]..sort((a, b) => a.price - b.price);
    final o = offers[offer.clamp(0, offers.length - 1)];
    Widget check(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(I.check, color: T.okInk, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(t, style: T.small)),
        ],
      ),
    );
    Widget badge(String letter, Color bg) => Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      alignment: Alignment.center,
      child: Text(letter, style: T.d(22, color: Colors.white)),
    );
    return Scaffold(
      backgroundColor: T.card,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: BackBtn(icon: I.close, label: 'Cancel and go back'),
                      ),
                      const SizedBox(height: 30),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          badge('F', T.accent),
                          const SizedBox(width: 14),
                          Row(
                            children: [
                              for (final col in [T.borderStrong, T.hint, T.ink]) ...[
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 10),
                              ],
                            ],
                          ),
                          badge(o.store[0], T.inverse),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text('Taking you to ${o.store}', textAlign: TextAlign.center, style: T.d(26)),
                      const SizedBox(height: 8),
                      Text(
                        'You\'ll finish checkout on their site.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: T.muted),
                      ),
                      const SizedBox(height: 22),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(20)),
                        child: Row(
                          children: [
                            Tile(
                              width: 64,
                              height: 64,
                              radius: 14,
                              color: tint(p.colourHex),
                              child: ProductArt(product: p, size: 48),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p.title, style: T.b15),
                                  Text(p.category == Category.accessory ? p.colourName : 'Size ${size.isEmpty ? '—' : size}', style: T.smallMuted),
                                ],
                              ),
                            ),
                            Text(money(o.price), style: T.d(18)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      check('Price from the shop feed of ${c.updated.isEmpty ? 'today' : c.updated}'),
                      if (o.delivery.isNotEmpty) check(o.delivery),
                      if (identical(offers.first, o) && offers.length > 1) check('Lowest of the ${offers.length} stores we checked'),
                      const Spacer(),
                      const Banner2('This is an affiliate link: we may earn a commission. You pay the same price.', tone: Tone.accent),
                      const SizedBox(height: 12),
                      Btn(
                        'Continue to ${o.store}',
                        block: true,
                        trailing: I.external,
                        onTap: () async {
                          final ok = await goToStore(s, c, p, o);
                          if (!ok && context.mounted) context.toast('Could not open ${o.store}');
                        },
                      ),
                      Btn('Not now', kind: BtnKind.link, color: T.greyPillInk, onTap: () => Navigator.pop(context)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Did you buy it?" — shown when the user comes back from a store.
bool _boughtOpen = false;

Future<void> showBought(BuildContext context) async {
  if (_boughtOpen) return; // already asking
  final s = AppScope.read(context);
  final info = s.pendingPurchase;
  final c = s.catalog ?? await s.loadCatalog();
  final p = info == null ? null : c?.product(info.productId);
  if (info == null || p == null) {
    s.pendingPurchase = null;
    return;
  }
  if (!context.mounted) return;
  Item? added;
  _boughtOpen = true;
  try {
    await showFSheet(
      context,
      (sheet) => StatefulBuilder(
        builder: (sheet, set) {
          if (added == null) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Tile(
                      width: 64,
                      height: 64,
                      radius: 16,
                      color: tint(p.colourHex),
                      child: ProductArt(product: p, size: 48),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Back from ${info.store}', style: T.smallMuted),
                          Text('Did you buy the ${p.title.toLowerCase()}?', style: T.d(22)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'We\'ll add it to your closet now, so it shows up in outfits before it even arrives.',
                  style: TextStyle(fontSize: 14, color: T.muted, height: 1.45),
                ),
                const SizedBox(height: 16),
                Btn(
                  'Yes, add to my closet',
                  block: true,
                  onTap: () {
                    final it = addProductToCloset(s, p, info.price);
                    s.pendingPurchase = null;
                    set(() => added = it);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Btn(
                        'Not yet',
                        kind: BtnKind.ghost,
                        block: true,
                        onTap: () {
                          s.pendingPurchase = null;
                          Navigator.pop(sheet);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Btn(
                        'Save for later',
                        kind: BtnKind.ghost,
                        block: true,
                        onTap: () {
                          s.putWish(WishEntry(p.id, DateTime.now().millisecondsSinceEpoch, info.price, true));
                          s.pendingPurchase = null;
                          Navigator.pop(sheet);
                          navigatorKey.currentState?.pushNamed('/wishlist');
                        },
                      ),
                    ),
                  ],
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: T.okSoft, shape: BoxShape.circle),
                  child: Icon(I.check, color: T.okInk, size: 28),
                ),
              ),
              const SizedBox(height: 16),
              Text('Added to your closet', style: T.d(24)),
              const SizedBox(height: 8),
              Text(
                'It goes with ${fitsCount(p, s.pieces)} of your pieces. Add a photo when it arrives for a real cutout.',
                style: TextStyle(fontSize: 14, color: T.muted, height: 1.45),
              ),
              const SizedBox(height: 16),
              Btn(
                'See outfits',
                kind: BtnKind.accent,
                block: true,
                onTap: () {
                  Navigator.pop(sheet);
                  openTab(navigatorKey.currentContext ?? context, 1, view: 0);
                },
              ),
              Btn(
                'Open the item',
                kind: BtnKind.link,
                onTap: () {
                  Navigator.pop(sheet);
                  navigatorKey.currentState?.pushNamed('/item/${added!.id}');
                },
              ),
            ],
          );
        },
      ),
    );
  } finally {
    _boughtOpen = false;
    // dismissed without an answer counts as "not yet": do not ask again for this purchase
    if (s.pendingPurchase?.at == info.at) s.pendingPurchase = null;
  }
}
