// Shopping: affiliate links, and the "did you buy it?" loop.
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../store/app_store.dart';
import 'outfits.dart';

Offer bestOffer(Product p) => p.offers.reduce((a, b) => b.price < a.price ? b : a);

/// Currency of the shop feed (ISO code); prices people type use it too.
String currencyCode = 'INR';

const _symbols = {'INR': '₹', 'USD': r'$', 'EUR': '€', 'GBP': '£', 'AED': 'AED ', 'SGD': r'S$', 'AUD': r'A$', 'CAD': r'C$', 'JPY': '¥'};

/// A price in the feed's currency: ₹1,23,456 (Indian grouping) or $123,456.
String money(num n) {
  final s = n.round().abs().toString();
  String grouped;
  if (currencyCode == 'INR' && s.length > 3) {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  } else {
    grouped = s.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  }
  return '${n < 0 ? '-' : ''}${_symbols[currencyCode] ?? '$currencyCode '}$grouped';
}

/// The store link with the affiliate tag filled in.
String affiliateUrl(Catalog c, Offer o) {
  final s = c.stores[o.store];
  if (s == null || s.affiliate.isEmpty) return o.url;
  return s.affiliate.replaceAll('{url}', o.url).replaceAll('{tag}', Uri.encodeComponent(s.tag));
}

/// Open the store, remember we sent the user there, and ask on return whether they bought it.
Future<bool> goToStore(AppStore store, Catalog c, Product p, Offer o) async {
  final url = affiliateUrl(c, o);
  store.addClick(Click(uid(), p.id, o.store, DateTime.now().millisecondsSinceEpoch, o.price));
  store.pendingPurchase = PendingPurchase(p.id, o.store, o.price, DateTime.now().millisecondsSinceEpoch);
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  // the store never opened: nothing to ask about later
  if (!opened) store.pendingPurchase = null;
  return opened;
}

/// A piece you already own that this product would nearly duplicate: same kind, same colour.
Item? ownedTwin(Product p, List<Item> items) {
  final colour = colourOf(name: p.colourName, hex: p.colourHex).name;
  final bought = items.where((it) => it.productId == p.id).firstOrNull; // from this very listing
  if (bought != null) return bought;
  for (final it in items) {
    if (it.category != p.category || it.colours.isEmpty || it.colours.first.name != colour) continue;
    if (it.style != null && it.style != p.style) continue;
    return it;
  }
  return null;
}

/// Add a bought product to the closet (photo can be taken when it arrives).
Item addProductToCloset(AppStore store, Product p, int price) {
  final c = colourOf(name: p.colourName, hex: p.colourHex);
  final it = Item(
    id: uid(),
    createdAt: DateTime.now().millisecondsSinceEpoch,
    name: p.title,
    category: p.category,
    style: p.style,
    colours: [colourInfoOf(c)],
    occasions: List.of(p.occasions),
    warmth: p.warmth,
    price: price,
    source: 'shop',
    productId: p.id,
    arriving: true,
  );
  store.putItems([it]);
  store.removeWish(p.id);
  return it;
}
