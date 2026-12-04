part of '../shop.dart';

// Shop a look: what you own, what to buy, and the stores.

class ShopLook extends StatefulWidget {
  final List<String> ids;
  const ShopLook({super.key, required this.ids});
  @override
  State<ShopLook> createState() => _ShopLookState();
}

class _ShopLookState extends State<ShopLook> {
  bool useOwn = true, saved = false;
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final c = s.catalog;
    if (c == null) {
      return const Screen(
        children: [
          Row(children: [BackBtn()]),
        ],
      );
    }
    final look = s.resolve(widget.ids);
    if (!look.any((p) => p.category == Category.top || p.category == Category.dress)) {
      return const Screen(
        children: [
          Row(children: [BackBtn()]),
          EmptyState(icon: I.bag, text: 'This look is no longer available.'),
        ],
      );
    }
    final rows = look.map((p) => (p.owned && useOwn) ? (p, true, null as Product?) : (p, false, p.product ?? _similar(p, c.products))).toList();
    final toBuy = rows.where((r) => !r.$2 && r.$3 != null).toList();
    final total = toBuy.fold<int>(0, (a, r) => a + bestOffer(r.$3!).price);
    final o = scoreOutfit(look, s.outfitContext);
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: T.bg,
      bottomNavigationBar: ActionBar(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${plural(toBuy.length, 'piece')} to buy', style: T.tinyMuted),
                Text(money(total), style: T.d(22)),
              ],
            ),
          ),
          Btn('Shop ${plural(toBuy.length, 'piece')}', kind: BtnKind.accent, onTap: toBuy.isEmpty ? null : () => context.go('/product/${toBuy.first.$3!.id}')),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: T.sand,
            padding: EdgeInsets.only(top: top + 30),
            child: Stack(
              children: [Collage(pieces: look, height: 220, bg: T.sand)],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(o.reasons.first.text.split(' — ').first, style: T.d(24)),
                Text(
                  !look.any((p) => p.owned)
                      ? '${plural(look.length, 'piece')} from the shop'
                      : (useOwn ? 'You own ${look.where((p) => p.owned).length} of ${look.length} pieces' : 'Showing every piece in the look'),
                  style: T.smallMuted,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ReasonChip(
                      relationLabel[o.relation]!,
                      swatches: look.where((p) => p.category != Category.shoes).take(2).map((p) => p.colour.hex).toList(),
                    ),
                    _ReasonChip(o.reason('weather').split(';').first),
                  ],
                ),
                const SizedBox(height: 14),
                // (nothing of yours in it: no own pieces to swap in)
                if (look.any((p) => p.owned))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(color: T.card, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Use pieces I own', style: T.b14),
                            Text('Only shop what\'s missing', style: T.tinyMuted),
                          ],
                        ),
                      ),
                      FSwitch(value: useOwn, onChanged: (v) => setState(() => useOwn = v), label: 'Use pieces I own'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                for (final r in rows) ...[
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: r.$2 ? T.okBg : null,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: r.$2 ? T.okLine : T.line2),
                    ),
                    child: Row(
                      children: [
                        Tile(
                          width: 52,
                          height: 52,
                          radius: 14,
                          color: tint(r.$1.colour.hex),
                          child: r.$2
                              ? PieceArt(piece: r.$1, size: 44)
                              : (r.$3 != null
                                    ? ProductArt(product: r.$3!, size: 44)
                                    : Silhouette(style: r.$1.style, category: r.$1.category, hex: r.$1.colour.hex, size: 44)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.$2 ? r.$1.name : (r.$3?.title ?? r.$1.name), style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(
                                r.$2
                                    ? 'In your closet'
                                    : (r.$3 != null
                                          ? (r.$3!.offers.length > 1 ? '${bestOffer(r.$3!).store} · lowest of ${r.$3!.offers.length} stores' : bestOffer(r.$3!).store)
                                          : 'Not in the shop'),
                                style: T.tinyMuted,
                              ),
                            ],
                          ),
                        ),
                        if (r.$2)
                          const Pill('Owned', tone: Tone.ok, icon: I.check)
                        else if (r.$3 != null)
                          Btn(money(bestOffer(r.$3!).price), small: true, onTap: () => context.go('/product/${r.$3!.id}')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 6),
                const Disclosure(),
              ],
            ),
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.startTop,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SizedBox(
          width: MediaQuery.of(context).size.width,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const BackBtn(glass: true, label: 'Back to looks'),
                const Spacer(),
                IconBtn(
                  saved ? I.heartFull : I.heart,
                  label: 'Save look',
                  glass: true,
                  fg: saved ? T.heart : T.ink,
                  onTap: () {
                    s.saveOutfit(
                      Outfit(
                        id: look.map((p) => p.key).join('|'),
                        name: 'Look · ${look.map((p) => p.colour.name.toLowerCase()).take(2).join(' & ')}',
                        itemIds: look.map((p) => p.key).toList(),
                        createdAt: DateTime.now().millisecondsSinceEpoch,
                        collection: 'Shop looks',
                        source: 'auto',
                      ),
                    );
                    setState(() => saved = true);
                    context.toast('Look saved');
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReasonChip extends StatelessWidget {
  final String text;
  final List<String> swatches;
  const _ReasonChip(this.text, {this.swatches = const []});
  @override
  Widget build(BuildContext context) => Container(
    height: 28,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(color: swatches.isNotEmpty ? T.accentSoft : T.card, borderRadius: BorderRadius.circular(14)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (swatches.isNotEmpty) ...[Swatches(swatches, size: 14), const SizedBox(width: 6)],
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: swatches.isNotEmpty ? T.accentInk : T.ink2),
          ),
        ),
      ],
    ),
  );
}
