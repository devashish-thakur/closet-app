part of '../shop.dart';

// A product: what it goes with, sizes, stores to compare.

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
              // a product with a picture can be tried on: its garment is cut out of the picture
              if (p.image != null && tryOnLayer(p.category, p.style) >= 0)
                Positioned(
                  right: 20,
                  bottom: 12,
                  child: Btn(
                    'Try it on',
                    small: true,
                    kind: BtnKind.ghost,
                    icon: Icons.accessibility_new_rounded,
                    onTap: () => context.go('/looks?try=1&cat=${p.category.name}&style=${Uri.encodeQueryComponent(p.style)}&link=${Uri.encodeQueryComponent(p.image!)}&name=${Uri.encodeQueryComponent(p.title)}'),
                  ),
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
                Text(offers.length > 1 ? 'Compare ${plural(offers.length, 'store')}' : 'Sold by', style: T.small.copyWith(fontWeight: FontWeight.w600)),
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
                                      if (k == 0 && offers.length > 1) const Pill('Lowest price', tone: Tone.ok),
                                      if (s.likedStores.contains(o.store)) const Pill('Your store', tone: Tone.accent),
                                    ],
                                  ),
                                  if (o.delivery.isNotEmpty) Text(o.delivery, style: T.tinyMuted),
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
