import 'package:material_ui/material_ui.dart';

import '../logic/outfits.dart';
import '../logic/shop.dart';
import '../models.dart';
import '../nav.dart';
import '../tryon/scene.dart' show tryOnLayer;
import '../ui/theme.dart';
import '../ui/widgets.dart';

part 'shop/discover.dart';
part 'shop/look.dart';
part 'shop/product.dart';
part 'shop/handoff.dart';
part 'shop/wishlist.dart';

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
