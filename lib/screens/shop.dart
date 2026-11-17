import 'package:material_ui/material_ui.dart';

import '../logic/outfits.dart';
import '../logic/shop.dart';
import '../models.dart';
import '../nav.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class Disclosure extends StatelessWidget {
  final bool center;
  const Disclosure({super.key, this.center = false});
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: center ? MainAxisAlignment.center : MainAxisAlignment.start,
    children: [
      if (!center) ...[Icon(I.info, size: 16, color: T.muted), const SizedBox(width: 6)],
      Flexible(
        child: Text(
          'Shop links are affiliate links. We may earn a commission at no extra cost to you.',
          textAlign: center ? TextAlign.center : TextAlign.start,
          style: T.tinyMuted.copyWith(height: 1.45),
        ),
      ),
    ],
  );
}

class ProductTile extends StatelessWidget {
  final Product p;
  final int n;
  const ProductTile({super.key, required this.p, required this.n});
  @override
  Widget build(BuildContext context) {
    final o = bestOffer(p);
    return Pressable(
      onTap: () => context.go('/product/${p.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tile(
            height: 150,
            color: tint(p.colourHex),
            overlays: [if (p.wasPrice != null && p.wasPrice! > o.price) const Positioned(left: 10, top: 10, child: Pill('Price drop', tone: Tone.ok))],
            child: Hero(
              tag: 'product-${p.id}',
              child: ProductArt(product: p, size: 96),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.title, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('${money(o.price)}${n > 0 ? ' · fits $n of your pieces' : ''}', style: T.tinyMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class DiscoverTab extends StatefulWidget {
  const DiscoverTab({super.key});
  @override
  State<DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends State<DiscoverTab> {
  String occ = 'For you';
  String cacheKey = '';
  List<Look> looks = [];
  List<(Product, int)> picks = [];

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final c = s.catalog;
    final ctx = s.outfitContext;
    final key = '${s.version}|$occ|${ctx.temp.round()}|${c != null}';
    if (c != null && key != cacheKey) {
      cacheKey = key;
      picks = s.shopProducts.map((p) => (p, fitsCount(p, s.pieces))).toList()..sort((a, b) => b.$2 - a.$2);
      picks = picks.take(8).toList();
    }
    final fresh = c == null ? null : s.looksFor(occ == 'For you' ? s.occasions : [occ]);
    looks = fresh ?? const [];
    final loadingLooks = c != null && fresh == null;
    final chips = {'For you', ...s.occasions, 'Evenings out', 'Travel'}.toList();
    final feature = looks.isNotEmpty ? looks.first : null;
    return Screen(
      children: [
        Row(
          children: [
            Expanded(child: Text('Shop looks', style: T.h1)),
            IconBtn(I.heart, label: 'Wishlist', onTap: () => context.go('/wishlist')),
          ],
        ),
        HScroll(
          children: [for (final o in chips) FChip(o, on: occ == o, onTap: () => setState(() => occ = o))],
        ),
        if (s.catalogError.isNotEmpty) Banner2(s.catalogError, tone: Tone.warn),
        if (c == null && s.catalogError.isEmpty) ...[
          Semantics(label: 'Loading the shop', child: const Shimmer(height: 300, radius: 22)),
          const Row(
            children: [
              Expanded(child: Shimmer(height: 190, radius: 18)),
              SizedBox(width: 12),
              Expanded(child: Shimmer(height: 190, radius: 18)),
            ],
          ),
        ],
        if (loadingLooks) const Shimmer(height: 300, radius: 22),
        if (feature != null)
          FCard(
            padding: EdgeInsets.zero,
            onTap: () => context.go('/look?ids=${feature.outfit.pieces.map((p) => p.key).join(',')}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  children: [
                    Collage(pieces: feature.outfit.pieces, height: 216, bg: T.sand),
                    if (feature.owned.isNotEmpty) const Positioned(left: 14, top: 14, child: Pill('Built on your closet', tone: Tone.dark)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(feature.title, style: T.d(19)),
                            Text('You own ${feature.owned.length} of ${feature.outfit.pieces.length} pieces', style: T.smallMuted),
                          ],
                        ),
                      ),
                      Btn(
                        'Shop ${plural(feature.missing.length, 'piece')}',
                        kind: BtnKind.accent,
                        small: true,
                        onTap: () => context.go('/look?ids=${feature.outfit.pieces.map((p) => p.key).join(',')}'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (feature != null) const Disclosure(),
        if (looks.length > 1) ...[
          Text('More looks for you', style: T.h3),
          Grid2(
            children: [
              for (final l in looks.skip(1))
                Pressable(
                  onTap: () => context.go('/look?ids=${l.outfit.pieces.map((p) => p.key).join(',')}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Collage(pieces: l.outfit.pieces, height: 170, bg: tint(l.outfit.pieces.first.colour.hex, 0.88)),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.title, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text('You own ${l.owned.length} of ${l.outfit.pieces.length}', style: T.tinyMuted),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (picks.isNotEmpty) ...[
          Text(s.pieces.isNotEmpty ? 'Pieces that fit your closet' : 'Popular pieces', style: T.h3),
          Grid2(
            children: [for (final (p, n) in picks) ProductTile(p: p, n: n)],
          ),
        ],
        if (feature == null) const Disclosure(),
      ],
    );
  }
}

Product? _similar(Piece p, List<Product> products) {
  final same = products.where((x) => x.category == p.category).toList();
  return same.where((x) => x.colourName == p.colour.name).firstOrNull ?? same.firstOrNull;
}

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
      backgroundColor: T.card,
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
                Text(useOwn ? 'You own ${look.where((p) => p.owned).length} of ${look.length} pieces' : 'Showing every piece in the look', style: T.smallMuted),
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
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(16)),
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
                                          ? '${bestOffer(r.$3!).store} · ${r.$3!.offers.length > 1 ? 'lowest of ${r.$3!.offers.length} stores' : '1 store'}'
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

class ProductPage extends StatefulWidget {
  final String id;
  const ProductPage({super.key, required this.id});
  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  int offer = 0;
  String? size;
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final c = s.catalog;
    final p = c?.product(widget.id);
    if (c == null) {
      return const Screen(
        children: [
          Row(children: [BackBtn()]),
        ],
      );
    }
    if (p == null) {
      return const Screen(
        children: [
          Row(children: [BackBtn()]),
          EmptyState(icon: I.bag, text: 'This product is no longer in the shop.'),
        ],
      );
    }
    final sizes = s.setting<Map<String, String>>('sizes', {'top': 'M', 'waist': '32', 'shoes': 'UK 9'});
    final sizeOpts = p.category == Category.bottom
        ? ['28', '30', '32', '34', '36']
        : (p.category == Category.shoes ? ['UK 7', 'UK 8', 'UK 9', 'UK 10'] : ['S', 'M', 'L', 'XL']);
    final mySize = size ?? (p.category == Category.bottom ? sizes['waist'] : (p.category == Category.shoes ? sizes['shoes'] : sizes['top'])) ?? sizeOpts[1];
    final n = fitsCount(p, s.pieces);
    final offers = [...p.offers]..sort((a, b) => a.price - b.price);
    final chosen = offers[offer.clamp(0, offers.length - 1)];
    final wish = s.wishlist[p.id];
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: T.card,
      bottomNavigationBar: ActionBar(
        column: true,
        children: [
          Btn(
            'Buy at ${chosen.store} · ${money(chosen.price)}',
            block: true,
            trailing: I.external,
            onTap: () => context.go('/leaving/${p.id}/$offer?size=${Uri.encodeQueryComponent(mySize)}'),
          ),
          Text('Affiliate link — we may earn a commission. Price set by the store.', textAlign: TextAlign.center, style: T.tinyMuted),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Stack(
            children: [
              Container(
                height: 270 + top,
                color: tint(p.colourHex, 0.84),
                padding: EdgeInsets.only(top: top + 30),
                alignment: Alignment.center,
                child: Hero(
                  tag: 'product-${p.id}',
                  child: ProductArt(product: p, size: 190),
                ),
              ),
              Positioned(left: 20, top: top + 16, child: const BackBtn(glass: true)),
              Positioned(
                right: 20,
                top: top + 16,
                child: IconBtn(
                  wish != null ? I.heartFull : I.heart,
                  label: wish != null ? 'Remove from wishlist' : 'Save to wishlist',
                  glass: true,
                  fg: wish != null ? T.heart : T.ink,
                  onTap: () {
                    if (wish != null) {
                      s.removeWish(p.id);
                      context.toast('Removed from wishlist');
                    } else {
                      s.putWish(WishEntry(p.id, DateTime.now().millisecondsSinceEpoch, offers.first.price, true));
                      context.toast('Saved — price drops will show in your notifications');
                    }
                  },
                ),
              ),
              if (n > 0)
                Positioned(
                  left: 20,
                  bottom: 16,
                  child: Pill('Goes with $n of your pieces', tone: Tone.accent, icon: I.layers, bg: T.card),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(p.title, style: T.d(24)),
                Text('${p.colourName} · ${p.occasions.join(', ')}', style: T.smallMuted),
                if (ownedTwin(p, s.items) case final twin?) ...[
                  const SizedBox(height: 12),
                  Banner2(
                    twin.productId == p.id
                        ? 'You bought this — it’s in your closet.'
                        : 'You already own ${isPluralName(twin.name) ? '' : (RegExp('^[aeiou]').hasMatch(twin.name.toLowerCase()) ? 'an ' : 'a ')}${twin.name.toLowerCase()} — this would be a near-duplicate.',
                    tone: twin.productId == p.id ? Tone.ok : Tone.warn,
                    icon: twin.productId == p.id ? I.check : Icons.content_copy_rounded,
                    trailing: Btn('See it', kind: BtnKind.link, small: true, onTap: () => context.go('/item/${twin.id}')),
                  ),
                ],
                if (fitsWith(p, s.pieces).isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Goes with', style: T.small.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  HScroll(
                    children: [
                      for (final q in fitsWith(p, s.pieces).take(8))
                        Tile(
                          width: 64,
                          height: 64,
                          radius: 14,
                          color: tint(q.colour.hex),
                          onTap: q.item == null ? null : () => context.go('/item/${q.key}'),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: PieceArt(piece: q, size: 44),
                          ),
                        ),
                    ],
                  ),
                ],
                if (p.category != Category.accessory) ...[
                  const SizedBox(height: 16),
                  Text('Size', style: T.small.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [for (final o in sizeOpts) FChip(o, on: mySize == o, onTap: () => setState(() => size = o))],
                  ),
                ],
                const SizedBox(height: 16),
                Text('Compare ${plural(offers.length, 'store')}', style: T.small.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                for (final (k, o) in offers.indexed) ...[
                  Semantics(
                    selected: k == offer,
                    button: true,
                    child: GestureDetector(
                      onTap: () => setState(() => offer = k),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: T.card,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: k == offer ? T.accent : T.divider, width: 1.5),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: k == offer ? T.accent : T.borderStrong, width: 2),
                              ),
                              alignment: Alignment.center,
                              child: k == offer
                                  ? Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(color: T.accent, shape: BoxShape.circle),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(o.store, style: T.b14),
                                      if (k == 0) const Pill('Lowest price', tone: Tone.ok),
                                      if (s.likedStores.contains(o.store)) const Pill('Your store', tone: Tone.accent),
                                    ],
                                  ),
                                  Text(o.delivery, style: T.tinyMuted),
                                ],
                              ),
                            ),
                            Text(money(o.price), style: T.d(17)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (p.wasPrice != null && p.wasPrice! > offers.first.price)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Pill('Was ${money(p.wasPrice!)} — down ${money(p.wasPrice! - offers.first.price)}', tone: Tone.ok),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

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
                      check(o.delivery),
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

class _ReasonChip extends StatelessWidget {
  final String text;
  final List<String> swatches;
  const _ReasonChip(this.text, {this.swatches = const []});
  @override
  Widget build(BuildContext context) => Container(
    height: 28,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(color: swatches.isNotEmpty ? T.accentSoft : T.bg, borderRadius: BorderRadius.circular(14)),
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
