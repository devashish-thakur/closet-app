part of '../shop.dart';

// The Shop tab: looks built on your closet and pieces that go with it.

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
                            Text(ownedLine(feature, long: true), style: T.smallMuted),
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
                            Text(ownedLine(l), style: T.tinyMuted),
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

/// What of a look you own ("You own 3 of 4 pieces"); a look all from the shop gives its price.
String ownedLine(Look l, {bool long = false}) => l.owned.isEmpty
    ? '${plural(l.outfit.pieces.length, 'piece')} · ${money(l.total)}'
    : 'You own ${l.owned.length} of ${l.outfit.pieces.length}${long ? ' pieces' : ''}';

Product? _similar(Piece p, List<Product> products) {
  final same = products.where((x) => x.category == p.category).toList();
  return same.where((x) => x.colourName == p.colour.name).firstOrNull ?? same.firstOrNull;
}
