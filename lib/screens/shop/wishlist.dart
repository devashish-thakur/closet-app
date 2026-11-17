part of '../shop.dart';

// Wishlist and price alerts.

class WishlistScreen extends StatelessWidget {
  const WishlistScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final c = s.catalog;
    final rows = [
      for (final e in s.wishlist.values.toList()..sort((a, b) => a.productId.compareTo(b.productId)))
        if (c?.product(e.productId) != null) (e, c!.product(e.productId)!),
    ];
    final drops = rows.where((r) => bestOffer(r.$2).price < r.$1.savedPrice).toList();
    final saving = drops.fold<int>(0, (a, r) => a + r.$1.savedPrice - bestOffer(r.$2).price);
    return Screen(
      children: [
        const Row(
          children: [
            BackBtn(),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Wishlist',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: T.display, fontSize: 26, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        if (drops.isNotEmpty)
          FCard(
            color: T.inverse,
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: const Color(0xFF0B5C45), borderRadius: BorderRadius.circular(14)),
                  child: const Icon(I.trend, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${plural(drops.length, 'price')} dropped',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                      Text(
                        'You\'d save ${money(saving)} buying ${drops.length == 1 ? 'it' : 'them'} today',
                        style: const TextStyle(fontSize: 12, color: Color(0xFFC9C9D1)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (rows.isEmpty)
          EmptyState(
            icon: I.heart,
            title: 'Nothing saved yet',
            text: 'Tap the heart on a product to watch its price.',
            action: Btn('Browse looks', onTap: () => openTab(context, 2)),
          )
        else
          for (final (e, p) in rows)
            FCard(
              padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
              onTap: () => context.go('/product/${p.id}'),
              child: Row(
                children: [
                  Tile(
                    width: 68,
                    height: 68,
                    radius: 14,
                    color: tint(p.colourHex),
                    child: ProductArt(product: p, size: 52),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.title, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text('${bestOffer(p).store} · fits ${fitsCount(p, s.pieces)} pieces', style: T.tinyMuted),
                        Row(
                          children: [
                            Text(money(bestOffer(p).price), style: T.d(16)),
                            if (bestOffer(p).price < e.savedPrice) ...[
                              const SizedBox(width: 6),
                              Text(money(e.savedPrice), style: T.tinyMuted.copyWith(decoration: TextDecoration.lineThrough)),
                              const SizedBox(width: 6),
                              Text(
                                '−${money(e.savedPrice - bestOffer(p).price)}',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: T.okInk),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconBtn(
                    e.alert ? I.bellOn : I.bell,
                    label: e.alert ? 'Turn off price alert' : 'Turn on price alert',
                    bg: e.alert ? T.accent : T.card,
                    fg: e.alert ? Colors.white : T.greyPillInk,
                    borderColor: e.alert ? T.accent : T.border,
                    onTap: () => s.putWish(WishEntry(e.productId, e.savedAt, e.savedPrice, !e.alert)),
                  ),
                ],
              ),
            ),
        Text('Turn on the bell to hear when a price drops. Store links are affiliate links — we may earn a commission at no cost to you.', style: T.tinyMuted),
      ],
    );
  }
}
