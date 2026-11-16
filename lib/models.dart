// Data the app keeps on the phone, and the shop feed format.
import 'engine/colors.dart';

enum Category { top, bottom, dress, outer, shoes, accessory }

class CategoryInfo {
  final Category id;
  final String label, plural;
  const CategoryInfo(this.id, this.label, this.plural);
}

const categories = [
  CategoryInfo(Category.top, 'Top', 'Tops'),
  CategoryInfo(Category.bottom, 'Bottom', 'Bottoms'),
  CategoryInfo(Category.dress, 'Dress', 'Dresses'),
  CategoryInfo(Category.outer, 'Outer layer', 'Outerwear'),
  CategoryInfo(Category.shoes, 'Shoes', 'Shoes'),
  CategoryInfo(Category.accessory, 'Accessory', 'Accessories'),
];

CategoryInfo catInfo(Category c) => categories.firstWhere((x) => x.id == c);
Category categoryFrom(String s) => Category.values.firstWhere((c) => c.name == s, orElse: () => Category.top);

const occasionsAll = ['Office', 'College', 'Casual', 'Weekend', 'Evenings out', 'Gym', 'Travel'];
const seasonsAll = ['Summer', 'Monsoon', 'Winter', 'All year'];

const stylesByCategory = {
  Category.top: ['tee', 'long sleeve', 'polo', 'shirt', 'blouse', 'sweater', 'tank', 'hoodie'],
  Category.bottom: ['jeans', 'chinos', 'trousers', 'skirt', 'shorts', 'joggers'],
  Category.dress: ['dress', 'jumpsuit'],
  Category.outer: ['jacket', 'overshirt', 'blazer', 'cardigan', 'coat'],
  Category.shoes: ['sneakers', 'loafers', 'boots', 'sandals', 'heels'],
  Category.accessory: ['bag', 'belt', 'scarf', 'hat', 'jewellery'],
};

List<String> _strs(Object? v) => v == null ? <String>[] : (v as List).map((e) => e.toString()).toList();

class Item {
  final String id;
  final int createdAt;
  String name;
  Category category;
  String? style;
  List<ColourInfo> colours;
  List<String> occasions;
  List<String> seasons;
  int warmth; // 1 light, 2 mid layer, 3 warm
  int? price; // what the user paid, for cost per wear
  String? image; // blob key of the transparent PNG cutout
  String? srcCrop; // blob key of the photo behind the cutout (same crop), for the Keep brush
  int? imageW, imageH;
  String source; // photo | scan | shop | manual
  String? productId;
  List<String> notes;
  bool arriving; // bought through the app, not yet photographed
  bool inWash; // in the laundry: left out of outfit picks
  bool patterned; // stripes, checks, prints

  Item({
    required this.id,
    required this.createdAt,
    required this.name,
    required this.category,
    this.style,
    required this.colours,
    List<String>? occasions,
    List<String>? seasons,
    this.warmth = 1,
    this.price,
    this.image,
    this.srcCrop,
    this.imageW,
    this.imageH,
    this.source = 'manual',
    this.productId,
    List<String>? notes,
    this.arriving = false,
    this.inWash = false,
    this.patterned = false,
  }) : occasions = occasions ?? [],
       seasons = seasons ?? [],
       notes = notes ?? [];

  Item copy() => Item.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt,
    'name': name,
    'category': category.name,
    'style': style,
    'colours': colours.map((c) => c.toJson()).toList(),
    'occasions': occasions,
    'seasons': seasons,
    'warmth': warmth,
    'price': price,
    'image': image,
    'srcCrop': srcCrop,
    'imageW': imageW,
    'imageH': imageH,
    'source': source,
    'productId': productId,
    'notes': notes,
    'arriving': arriving,
    'inWash': inWash,
    'patterned': patterned,
  };

  factory Item.fromJson(Map<String, dynamic> j) => Item(
    id: j['id'] as String,
    createdAt: (j['createdAt'] as num).toInt(),
    name: j['name'] as String,
    category: categoryFrom(j['category'] as String),
    style: j['style'] as String?,
    colours: ((j['colours'] as List?) ?? []).map((c) => ColourInfo.fromJson(Map<String, dynamic>.from(c as Map))).toList(),
    occasions: _strs(j['occasions']),
    seasons: _strs(j['seasons']),
    warmth: (j['warmth'] as num?)?.toInt() ?? 1,
    price: (j['price'] as num?)?.toInt(),
    image: j['image'] as String?,
    srcCrop: j['srcCrop'] as String?,
    imageW: (j['imageW'] as num?)?.toInt(),
    imageH: (j['imageH'] as num?)?.toInt(),
    source: j['source'] as String? ?? 'manual',
    productId: j['productId'] as String?,
    notes: _strs(j['notes']),
    arriving: j['arriving'] as bool? ?? false,
    inWash: j['inWash'] as bool? ?? false,
    patterned: j['patterned'] as bool? ?? false,
  );
}

class WearLog {
  final String id;
  final String date; // yyyy-mm-dd
  List<String> itemIds;
  WearLog(this.id, this.date, this.itemIds);
  Map<String, dynamic> toJson() => {'id': id, 'date': date, 'itemIds': itemIds};
  factory WearLog.fromJson(Map<String, dynamic> j) => WearLog(j['id'] as String, j['date'] as String, _strs(j['itemIds']));
}

class Outfit {
  final String id;
  String name;
  List<String> itemIds;
  final int createdAt;
  String? collection;
  bool favourite;
  String source; // auto | manual
  Outfit({required this.id, required this.name, required this.itemIds, required this.createdAt, this.collection, this.favourite = true, this.source = 'auto'});
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'itemIds': itemIds,
    'createdAt': createdAt,
    'collection': collection,
    'favourite': favourite,
    'source': source,
  };
  factory Outfit.fromJson(Map<String, dynamic> j) => Outfit(
    id: j['id'] as String,
    name: j['name'] as String,
    itemIds: _strs(j['itemIds']),
    createdAt: (j['createdAt'] as num).toInt(),
    collection: j['collection'] as String?,
    favourite: j['favourite'] as bool? ?? true,
    source: j['source'] as String? ?? 'auto',
  );
}

class Plan {
  final String date;
  List<String> itemIds;
  String occasion;
  Plan(this.date, this.itemIds, this.occasion);
  Map<String, dynamic> toJson() => {'date': date, 'itemIds': itemIds, 'occasion': occasion};
  factory Plan.fromJson(Map<String, dynamic> j) => Plan(j['date'] as String, _strs(j['itemIds']), j['occasion'] as String? ?? 'Casual');
}

class WishEntry {
  final String productId;
  final int savedAt;
  final int savedPrice;
  bool alert;
  WishEntry(this.productId, this.savedAt, this.savedPrice, this.alert);
  Map<String, dynamic> toJson() => {'productId': productId, 'savedAt': savedAt, 'savedPrice': savedPrice, 'alert': alert};
  factory WishEntry.fromJson(Map<String, dynamic> j) =>
      WishEntry(j['productId'] as String, (j['savedAt'] as num).toInt(), (j['savedPrice'] as num).toInt(), j['alert'] as bool? ?? true);
}

class Click {
  final String id, productId, store;
  final int at, price;
  Click(this.id, this.productId, this.store, this.at, this.price);
  Map<String, dynamic> toJson() => {'id': id, 'productId': productId, 'store': store, 'at': at, 'price': price};
  factory Click.fromJson(Map<String, dynamic> j) =>
      Click(j['id'] as String, j['productId'] as String, j['store'] as String, (j['at'] as num).toInt(), (j['price'] as num).toInt());
}

// --------------------------------------------------------------- catalog (affiliate feed)
class Offer {
  final String store;
  final int price;
  final String url, delivery;
  Offer(this.store, this.price, this.url, this.delivery);
  factory Offer.fromJson(Map<String, dynamic> j) =>
      Offer(j['store'] as String, (j['price'] as num).toInt(), j['url'] as String, j['delivery'] as String? ?? '');
  Map<String, dynamic> toJson() => {'store': store, 'price': price, 'url': url, 'delivery': delivery};
}

class Product {
  final String id, title, style;
  final Category category;
  final String colourName, colourHex;
  final int warmth;
  final List<String> occasions;
  final List<Offer> offers;
  final int? wasPrice;
  final String? image; // product photo URL from the feed, if any
  Product({
    required this.id,
    required this.title,
    required this.style,
    required this.category,
    required this.colourName,
    required this.colourHex,
    required this.warmth,
    required this.occasions,
    required this.offers,
    this.wasPrice,
    this.image,
  });
  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id: j['id'] as String,
    title: j['title'] as String,
    style: j['style'] as String? ?? '',
    category: categoryFrom(j['category'] as String),
    colourName: (j['colour'] as Map)['name'] as String,
    colourHex: (j['colour'] as Map)['hex'] as String,
    warmth: (j['warmth'] as num?)?.toInt() ?? 1,
    occasions: _strs(j['occasions']),
    offers: (j['offers'] as List).map((o) => Offer.fromJson(Map<String, dynamic>.from(o as Map))).toList(),
    wasPrice: (j['wasPrice'] as num?)?.toInt(),
    image: (j['image'] as String?)?.trim().isEmpty ?? true ? null : (j['image'] as String).trim(),
  );
}

class StoreInfo {
  final String affiliate, tag, delivery;
  StoreInfo(this.affiliate, this.tag, this.delivery);
  factory StoreInfo.fromJson(Map<String, dynamic> j) => StoreInfo(j['affiliate'] as String? ?? '', j['tag'] as String? ?? '', j['delivery'] as String? ?? '');
}

class Catalog {
  final String currency, updated;
  final Map<String, StoreInfo> stores;
  final List<Product> products;
  Catalog(this.currency, this.updated, this.stores, this.products);
  factory Catalog.fromJson(Map<String, dynamic> j) => Catalog(
    j['currency'] as String? ?? 'INR',
    j['updated'] as String? ?? '',
    (j['stores'] as Map).map((k, v) => MapEntry(k as String, StoreInfo.fromJson(Map<String, dynamic>.from(v as Map)))),
    (j['products'] as List).map((p) => Product.fromJson(Map<String, dynamic>.from(p as Map))).toList(),
  );
  Product? product(String id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }
}
