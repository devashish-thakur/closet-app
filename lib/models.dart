// Data the app keeps on the phone, and the shop feed format.
import 'engine/colors.dart';
import 'tryon/straight.dart' show keptIssues, straightIssueFor;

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
  Category.top: ['tee', 'long sleeve', 'polo', 'shirt', 'blouse', 'kurta', 'sweater', 'tank', 'tube top', 'hoodie'],
  Category.bottom: ['jeans', 'chinos', 'trousers', 'skirt', 'shorts', 'joggers'],
  Category.dress: ['dress', 'jumpsuit'],
  Category.outer: ['jacket', 'overshirt', 'blazer', 'cardigan', 'coat'],
  Category.shoes: ['sneakers', 'loafers', 'boots', 'sandals', 'heels'],
  Category.accessory: ['bag', 'belt', 'scarf', 'hat', 'necklace', 'earrings', 'bracelet', 'watch', 'anklet', 'ring', 'jewellery'],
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
  List<double>? joints; // cut from a worn photo: the wearer's joints in cutout pixels (for the try-on)
  // why it cannot be tried on, for each way it could be worn (see tryon/straight.dart)
  Map<String, String>? straightIssues;

  /// Why it cannot be tried on as what it is now: its photo is not straight (null: it can, or it
  /// is not known, for pieces from before this was checked).
  String? get notStraight => straightIssueFor(straightIssues, category, style);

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
    this.joints,
    this.straightIssues,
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
    'joints': ?joints,
    'straight': ?straightIssues,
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
    joints: _nums(j['joints']),
    straightIssues: _issues(j),
  );
}

/// The straight-photo verdicts kept with a piece ('notStraight' was the one for its category, in
/// the first version that kept it).
Map<String, String>? _issues(Map<String, dynamic> j) {
  final m = j['straight'];
  if (m is Map) return keptIssues({for (final e in m.entries) '${e.key}': '${e.value}'});
  final old = j['notStraight'];
  if (old is! String) return null;
  return switch (j['category']) {
    'bottom' => {'bottom': old},
    'dress' => {'full': old},
    'top' || 'outer' => {'top': old},
    _ => null,
  };
}

List<double>? _nums(Object? v) => v is List && v.isNotEmpty ? [for (final e in v) (e as num).toDouble()] : null;

/// The full-body photo clothes are tried on, and where the person's joints are in it.
class TryOnBody {
  final String photo; // blob key (JPEG)
  final int w, h;
  final List<double> joints; // x, y pairs in photo pixels (see tryon/fit.dart)

  /// Blob key of a PNG the size of the photo: where the person's own clothes are (R top or
  /// dress, G bottoms or dress, B the person). Null until worked out.
  final String? clothes;

  /// The clothes in the photo are loose (they may show around new ones).
  final bool loose;

  /// The head (nose, left ear, right ear, left eye, right eye: x, y pairs), for a hat; null for
  /// photos kept before it was noted.
  final List<double>? head;

  /// The hands (left pinky, index, thumb, then the right ones: x, y pairs), for a ring; null for
  /// photos kept before they were noted.
  final List<double>? hands;
  TryOnBody(this.photo, this.w, this.h, this.joints, {this.clothes, this.loose = false, this.head, this.hands});
  TryOnBody withClothes(String? key, {bool loose = false}) => TryOnBody(photo, w, h, joints, clothes: key, loose: loose, head: head, hands: hands);
  Map<String, dynamic> toJson() => {
    'photo': photo,
    'w': w,
    'h': h,
    'joints': joints,
    'clothes': ?clothes,
    if (loose) 'loose': true,
    'head': ?head,
    'hands': ?hands,
  };
  static TryOnBody? fromJson(Object? j) {
    if (j is! Map || j['photo'] is! String) return null;
    final joints = _nums(j['joints']);
    if (joints == null || joints.length != 24) return null;
    return TryOnBody(
      j['photo'] as String,
      (j['w'] as num).toInt(),
      (j['h'] as num).toInt(),
      joints,
      clothes: j['clothes'] as String?,
      loose: j['loose'] as bool? ?? false,
      head: _nums(j['head'])?.length == 10 ? _nums(j['head']) : null,
      hands: _nums(j['hands'])?.length == 12 ? _nums(j['hands']) : null,
    );
  }
}

/// One garment separated from a picture of a look (not in the closet unless the user adds it).
class LookPiece {
  final String image; // blob key of the transparent PNG cutout
  final String? srcCrop;
  final int w, h;
  Category category;
  String name;
  String? style; // an accessory's kind can be picked after it is cut out
  final List<ColourInfo> colours;
  final bool patterned;
  final List<double>? joints;
  Map<String, String>? straightIssues; // why it cannot be tried on, for each way it could be worn (worked out again when the check changes)
  String? get notStraight => straightIssueFor(straightIssues, category, style);
  String? itemId; // the closet item made from it, once added
  LookPiece({
    required this.image,
    this.srcCrop,
    required this.w,
    required this.h,
    required this.category,
    required this.name,
    this.style,
    required this.colours,
    this.patterned = false,
    this.joints,
    this.straightIssues,
    this.itemId,
  });
  Map<String, dynamic> toJson() => {
    'image': image,
    'srcCrop': srcCrop,
    'w': w,
    'h': h,
    'category': category.name,
    'name': name,
    'style': style,
    'colours': colours.map((c) => c.toJson()).toList(),
    'patterned': patterned,
    'joints': ?joints,
    'straight': ?straightIssues,
    'itemId': ?itemId,
  };
  factory LookPiece.fromJson(Map<String, dynamic> j) => LookPiece(
    image: j['image'] as String,
    srcCrop: j['srcCrop'] as String?,
    w: (j['w'] as num).toInt(),
    h: (j['h'] as num).toInt(),
    category: categoryFrom(j['category'] as String),
    name: j['name'] as String,
    style: j['style'] as String?,
    colours: ((j['colours'] as List?) ?? []).map((c) => ColourInfo.fromJson(Map<String, dynamic>.from(c as Map))).toList(),
    patterned: j['patterned'] as bool? ?? false,
    joints: _nums(j['joints']),
    straightIssues: _issues(j),
    itemId: j['itemId'] as String?,
  );
}

/// A look made from a picture or a shop link: the picture, where it came from, and its garments.
class SavedLook {
  final String id;
  final int createdAt;
  String name;
  final String? link; // the page it came from, if it came from a link
  final String? photo; // blob key of the picture (small JPEG)
  final List<LookPiece> pieces;
  SavedLook({required this.id, required this.createdAt, required this.name, this.link, this.photo, required this.pieces});
  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt,
    'name': name,
    'link': link,
    'photo': photo,
    'pieces': pieces.map((p) => p.toJson()).toList(),
  };
  factory SavedLook.fromJson(Map<String, dynamic> j) => SavedLook(
    id: j['id'] as String,
    createdAt: (j['createdAt'] as num).toInt(),
    name: j['name'] as String? ?? 'Look',
    link: j['link'] as String?,
    photo: j['photo'] as String?,
    pieces: ((j['pieces'] as List?) ?? []).map((p) => LookPiece.fromJson(Map<String, dynamic>.from(p as Map))).toList(),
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
