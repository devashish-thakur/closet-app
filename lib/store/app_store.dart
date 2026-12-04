// Everything the user owns, kept on the phone. One ChangeNotifier the whole UI listens to.
import 'dart:async';
import 'dart:isolate';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../logic/outfits.dart';
import '../logic/shop.dart' show currencyCode, ownedTwin;
import '../logic/weather.dart';
import '../models.dart';
import 'storage.dart';

final _rnd = math.Random();
String uid() => '${_rnd.nextInt(0x7fffffff).toRadixString(36)}${DateTime.now().millisecondsSinceEpoch.toRadixString(36).substring(4)}';

String todayISO([DateTime? d]) {
  final x = d ?? DateTime.now();
  return '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
}

DateTime parseISO(String iso) => DateTime(int.parse(iso.substring(0, 4)), int.parse(iso.substring(5, 7)), int.parse(iso.substring(8, 10)), 12);
String addDays(String iso, int n) => todayISO(parseISO(iso).add(Duration(days: n)));
int daysBetween(String a, String b) => (parseISO(b).difference(parseISO(a)).inHours / 24).round();

class PendingPurchase {
  final String productId, store;
  final int price, at;
  PendingPurchase(this.productId, this.store, this.price, this.at);
  Map<String, dynamic> toJson() => {'productId': productId, 'store': store, 'price': price, 'at': at};
  static PendingPurchase? fromJson(Object? j) {
    if (j is! Map) return null;
    return PendingPurchase(j['productId'] as String, j['store'] as String, (j['price'] as num).toInt(), (j['at'] as num).toInt());
  }
}

class AppStore extends ChangeNotifier {
  AppStore({Storage? storage}) : storage = storage ?? createStorage();
  final Storage storage;

  bool loaded = false;
  List<Item> items = [];
  List<WearLog> wears = [];
  List<Outfit> outfits = [];
  Map<String, Plan> plans = {};
  Map<String, WishEntry> wishlist = {};
  List<Click> clicks = [];
  List<SavedLook> looks = []; // looks made from pictures and shop links
  Map<String, dynamic> settings = {};

  Catalog? catalog;
  String catalogError = '';
  Weather? weather;

  int _version = 0;
  int get version => _version;

  // ------------------------------------------------------------ load / save
  Future<void> load() async {
    var readOk = false; // a closet file was read without errors
    try {
      final s = await storage.readDb();
      if (s != null) {
        _fromJson(jsonDecode(s) as Map<String, dynamic>);
        readOk = true;
      }
    } catch (e) {
      // keep the unreadable file aside so the empty closet saved later cannot destroy it
      debugPrint('Could not read the closet: $e');
      try {
        await storage.keepBrokenDb();
      } catch (_) {}
    }
    loaded = true;
    _changed(save: false);
    if (readOk) unawaited(_cleanOrphans());
    unawaited(loadCatalog());
    unawaited(refreshWeather());
  }

  void _fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => ((j[k] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    items = list('items').map(Item.fromJson).toList();
    wears = list('wears').map(WearLog.fromJson).toList();
    outfits = list('outfits').map(Outfit.fromJson).toList();
    plans = {for (final p in list('plans').map(Plan.fromJson)) p.date: p};
    _refsUndo.clear();
    // drop references to items that no longer exist (older versions kept them)
    final ids = {for (final it in items) it.id};
    bool live(String k) => k.startsWith('p:') || ids.contains(k);
    for (final p in plans.values) {
      p.itemIds = p.itemIds.where(live).toList();
    }
    plans.removeWhere((_, p) => p.itemIds.isEmpty);
    for (final o in outfits) {
      o.itemIds = o.itemIds.where(live).toList();
    }
    outfits.removeWhere((o) => o.itemIds.isEmpty);
    wishlist = {for (final w in list('wishlist').map(WishEntry.fromJson)) w.productId: w};
    clicks = list('clicks').map(Click.fromJson).toList();
    looks = list('looks').map(SavedLook.fromJson).toList();
    settings = Map<String, dynamic>.from((j['settings'] as Map?) ?? {});
  }

  Map<String, dynamic> toJson() => {
    'app': 'fitted',
    'version': 1,
    'items': items.map((e) => e.toJson()).toList(),
    'wears': wears.map((e) => e.toJson()).toList(),
    'outfits': outfits.map((e) => e.toJson()).toList(),
    'plans': plans.values.map((e) => e.toJson()).toList(),
    'wishlist': wishlist.values.map((e) => e.toJson()).toList(),
    'clicks': clicks.map((e) => e.toJson()).toList(),
    'looks': looks.map((e) => e.toJson()).toList(),
    'settings': settings,
  };

  Timer? _saveTimer;
  void _changed({bool save = true}) {
    _version++;
    _pieces = null;
    _lastWorn = null;
    _counts = null;
    notifyListeners();
    if (save) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 250), flush);
    }
  }

  Future<void> _writes = Future.value();

  /// Save now. Writes run one after another (each a snapshot of the state when it was asked
  /// for), and nothing is written before the closet has been loaded.
  Future<void> flush() {
    _saveTimer?.cancel();
    if (!loaded) return Future.value();
    final json = jsonEncode(toJson());
    return _writes = _writes.then((_) => storage.writeDb(json)).catchError((Object e) => debugPrint('Could not save the closet: $e'));
  }

  /// Images no item or pending import refers to (left behind when the app was closed while an
  /// Undo was still on offer). Only runs after a successful load.
  /// The saved copy of a custom product feed (a file next to the images, never cleaned up as one).
  static const catalogCacheKey = 'catalog-feed-cache';

  Future<void> _cleanOrphans() async {
    try {
      // list first: anything saved after this moment is never touched
      final stored = await storage.blobKeys();
      final used = <String>{
        catalogCacheKey,
        for (final it in items) ...[?it.image, ?it.srcCrop],
        ..._lookAndBodyImages,
        for (final m in (settings['pendingImports'] as List?) ?? const []) ...[
          if (m is Map) ...[?m['png'] as String?, ?m['src'] as String?],
        ],
      };
      for (final k in stored) {
        if (!used.contains(k)) await storage.deleteBlob(k);
      }
      // fit adjustments of pieces that are gone
      final adjust = settings['tryOnAdjust'];
      if (adjust is Map && adjust.keys.any((k) => !used.contains(k))) {
        setSetting('tryOnAdjust', {
          for (final e in adjust.entries)
            if (used.contains(e.key)) e.key: e.value,
        });
      }
    } catch (e) {
      debugPrint('Image clean-up skipped: $e');
    }
  }

  /// Images kept for saved looks and the try-on photo.
  List<String> get _lookAndBodyImages => [
    for (final l in looks) ...[
      ?l.photo,
      for (final p in l.pieces) ...[p.image, ?p.srcCrop],
    ],
    ?tryOnBody?.photo,
    ?tryOnBody?.clothes,
  ];

  // ------------------------------------------------------------ looks from pictures
  SavedLook? look(String id) {
    for (final l in looks) {
      if (l.id == id) return l;
    }
    return null;
  }

  void putLook(SavedLook l) {
    looks.removeWhere((x) => x.id == l.id);
    looks.insert(0, l);
    _changed();
  }

  /// A look's piece was changed (an accessory's kind picked): saved, the look keeps its place.
  void lookPieceChanged() => _changed();

  /// What the person changed on a closet item that came from a look (its style: a top marked
  /// strapless; its straight-photo verdicts), carried back to the look's piece, so the look and
  /// its try-on say the same as the item.
  void syncLookPieces(Item it) {
    var any = false;
    for (final l in looks) {
      for (final p in l.pieces) {
        // (a style belongs to its category: an item made something else keeps the piece as it was)
        if (p.itemId != it.id || p.category != it.category) continue;
        // (the verdicts belong to a picture: only while the piece still shows the item's)
        final issues = p.image == it.image ? it.straightIssues : p.straightIssues;
        if (p.style == it.style && mapEquals(p.straightIssues, issues)) continue;
        p.style = it.style;
        p.straightIssues = issues;
        any = true;
      }
    }
    if (any) _changed();
  }

  /// Forget a look; its pictures go too, except cutouts that became closet items.
  Future<void> deleteLook(String id) async {
    final l = look(id);
    if (l == null) return;
    looks.remove(l);
    _changed();
    final kept = {
      for (final it in items) ...[?it.image, ?it.srcCrop],
    };
    for (final k in [
      ?l.photo,
      // a piece that became a closet item: its pictures are the item's (even one deleted a moment
      // ago, which Undo may bring back; once it is gone for good they are cleaned up)
      for (final p in l.pieces)
        if (p.itemId == null) ...[p.image, ?p.srcCrop],
    ]) {
      if (kept.contains(k)) continue;
      _dropBlob(k);
      await storage.deleteBlob(k).catchError((_) {});
    }
  }

  void _dropBlob(String k) {
    final c = _blobCache.remove(k);
    if (c != null) _blobBytes -= c.length;
  }

  /// Put a look's garment in the closet (its pictures are shared with the look).
  Item addLookPiece(SavedLook l, LookPiece p) {
    final existing = p.itemId == null ? null : item(p.itemId!);
    if (existing != null) return existing;
    final it = Item(
      id: uid(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      name: p.name,
      category: p.category,
      style: p.style,
      colours: p.colours,
      warmth: p.category == Category.outer ? 2 : 1,
      image: p.image,
      srcCrop: p.srcCrop,
      imageW: p.w,
      imageH: p.h,
      source: 'look',
      patterned: p.patterned,
      joints: p.joints,
      straightIssues: p.straightIssues,
    );
    p.itemId = it.id;
    putItems([it]);
    return it;
  }

  // ------------------------------------------------------------ try-on photo
  /// The full-body photo clothes are tried on: a picture and where the joints are in it.
  TryOnBody? get tryOnBody => TryOnBody.fromJson(settings['tryOnBody']);
  Future<void> setTryOnBody(TryOnBody? b) async {
    final was = tryOnBody;
    setSetting('tryOnBody', b?.toJson());
    for (final old in [?was?.photo, ?was?.clothes]) {
      if (old == b?.photo || old == b?.clothes) continue;
      _dropBlob(old);
      await storage.deleteBlob(old).catchError((_) {});
    }
  }

  // ------------------------------------------------------------ settings
  T setting<T>(String key, T fallback) {
    final v = settings[key];
    if (v == null) return fallback;
    if (fallback is List<String> && v is List) return v.map((e) => e.toString()).toList() as T;
    if (fallback is Map<String, String> && v is Map) return v.map((k, x) => MapEntry(k.toString(), x.toString())) as T;
    if (fallback is Map<String, int> && v is Map) return v.map((k, x) => MapEntry(k.toString(), (x as num).toInt())) as T;
    if (fallback is double && v is num) return v.toDouble() as T;
    if (fallback is int && v is num) return v.toInt() as T;
    return v is T ? v : fallback;
  }

  void setSetting(String key, Object? value) {
    if (value == null) {
      settings.remove(key);
    } else {
      settings[key] = value;
    }
    _changed();
    if (key == 'place' || key == 'manualTemp') unawaited(refreshWeather());
  }

  String get name => setting<String>('name', '');
  List<String> get occasions => setting<List<String>>('occasions', ['Office', 'Weekend']);
  bool get onboarded => setting<bool>('onboarded', false);

  // ------------------------------------------------------------ blobs (images)
  /// Recently used images in memory, least recently used first, kept under a byte budget.
  final Map<String, Uint8List> _blobCache = {};
  int _blobBytes = 0;
  static const _blobBudget = 48 * 1024 * 1024;

  void _cacheBlob(String key, Uint8List b) {
    // a view over a bigger buffer (encoders over-allocate) would keep all of it alive
    if (b.lengthInBytes != b.buffer.lengthInBytes) b = Uint8List.fromList(b);
    final old = _blobCache.remove(key);
    if (old != null) _blobBytes -= old.length;
    _blobCache[key] = b;
    _blobBytes += b.length;
    while (_blobBytes > _blobBudget && _blobCache.length > 1) {
      final k = _blobCache.keys.first;
      _blobBytes -= _blobCache.remove(k)!.length;
    }
  }

  Future<String> putBlob(Uint8List bytes, String ext) async {
    final key = '${uid()}.$ext';
    _cacheBlob(key, bytes);
    await storage.writeBlob(key, bytes);
    return key;
  }

  @visibleForTesting
  int get blobCacheBytes => _blobBytes;

  Uint8List? cachedBlob(String key) {
    final c = _blobCache[key];
    if (c != null) _cacheBlob(key, c); // now the most recently used
    return c;
  }

  Future<Uint8List?> blob(String key) async {
    final c = cachedBlob(key);
    if (c != null) return c;
    final b = await storage.readBlob(key);
    if (b != null) _cacheBlob(key, b);
    return b;
  }

  // ------------------------------------------------------------ items
  Item? item(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  List<Item> get itemsNewestFirst => [...items]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  void putItems(List<Item> list) {
    for (final it in list) {
      for (final undo in _refsUndo.remove(it.id)?.reversed ?? const <void Function()>[]) {
        undo();
      }
      final k = items.indexWhere((x) => x.id == it.id);
      if (k >= 0) {
        items[k] = it;
      } else {
        items.add(it);
      }
    }
    _changed();
  }

  /// Removes an item. Its images stay until [purgeImages] (once Undo is no longer offered).
  Item? deleteItem(String id) {
    final it = item(id);
    if (it == null) return null;
    items.removeWhere((x) => x.id == id);
    // plans and saved outfits let go of it too; one with no top or dress left goes. Undo (putItems) puts all back.
    final undo = <void Function()>[];
    for (final p in plans.values.toList()) {
      if (!p.itemIds.contains(id)) continue;
      p.itemIds = p.itemIds.where((k) => k != id).toList();
      if (!_hasBase(p.itemIds)) plans.remove(p.date);
      undo.add(() {
        if (!p.itemIds.contains(id)) p.itemIds = [...p.itemIds, id];
        plans.putIfAbsent(p.date, () => p);
      });
    }
    for (final o in outfits.toList()) {
      if (!o.itemIds.contains(id)) continue;
      o.itemIds = o.itemIds.where((k) => k != id).toList();
      if (!_hasBase(o.itemIds)) outfits.remove(o);
      undo.add(() {
        if (!o.itemIds.contains(id)) o.itemIds = [...o.itemIds, id];
        if (!outfits.contains(o)) outfits.add(o);
      });
    }
    _refsUndo[id] = undo;
    _changed();
    return it;
  }

  final _refsUndo = <String, List<void Function()>>{};

  /// Whether these item ids / catalog keys still make an outfit (a top or a dress).
  bool _hasBase(List<String> ids) => ids.any((k) {
    if (k.startsWith('p:')) {
      final p = catalog?.product(k.substring(2));
      return p == null || p.category == Category.top || p.category == Category.dress; // unknown right now: keep it
    }
    final c = item(k)?.category;
    return c == Category.top || c == Category.dress;
  });

  /// Deletes the images of items that are gone for good (not restored in the meantime).
  Future<void> purgeImages(Iterable<Item> gone) async {
    for (final it in gone) {
      _refsUndo.remove(it.id); // Undo is no longer on offer
      if (item(it.id) != null) continue; // restored
      final shared = _lookAndBodyImages.toSet(); // an item made from a look shares the look's pictures
      for (final k in [it.image, it.srcCrop]) {
        if (k == null || shared.contains(k)) continue;
        final c = _blobCache.remove(k);
        if (c != null) _blobBytes -= c.length;
        await storage.deleteBlob(k);
      }
    }
  }

  void restoreItem(Item it) => putItems([it]);

  // ------------------------------------------------------------ wear log
  WearLog? wearOn(String date) {
    for (final w in wears) {
      if (w.date == date) return w;
    }
    return null;
  }

  void logWear(List<String> ids, [String? date]) {
    ids = ids.where((k) => item(k) != null).toList(); // never log deleted pieces or shop products
    if (ids.isEmpty) return;
    final d = date ?? todayISO();
    final w = wearOn(d);
    if (w != null) {
      w.itemIds = {...w.itemIds, ...ids}.toList();
    } else {
      wears.add(WearLog(uid(), d, ids));
    }
    _changed();
  }

  /// Put a day's log back exactly as it was (Undo), even pieces that have since been deleted.
  void restoreWear(WearLog log) {
    wears.removeWhere((w) => w.date == log.date);
    wears.add(WearLog(log.id, log.date, List.of(log.itemIds)));
    _changed();
  }

  /// Re-derive everything that depends on today's date (called when the app comes back on a new day).
  void newDay() => _changed(save: false);

  void unlogWear(List<String> ids, [String? date]) {
    final w = wearOn(date ?? todayISO());
    if (w == null) return;
    w.itemIds = w.itemIds.where((i) => !ids.contains(i)).toList();
    if (w.itemIds.isEmpty) wears.remove(w);
    _changed();
  }

  Map<String, int>? _lastWorn, _counts;

  /// Days since each item was last worn.
  Map<String, int> get lastWorn {
    if (_lastWorn != null) return _lastWorn!;
    final today = todayISO();
    final m = <String, int>{};
    for (final w in wears) {
      final d = daysBetween(w.date, today);
      for (final id in w.itemIds) {
        if (d >= 0 && (!m.containsKey(id) || d < m[id]!)) m[id] = d;
      }
    }
    return _lastWorn = m;
  }

  /// Days since the item was last worn, or since it was added if it never has been.
  int idleDays(Item it) => lastWorn[it.id] ?? math.max(0, daysBetween(todayISO(DateTime.fromMillisecondsSinceEpoch(it.createdAt)), todayISO()));

  Map<String, int> get wearCounts {
    if (_counts != null) return _counts!;
    final m = <String, int>{};
    for (final w in wears) {
      for (final id in w.itemIds) {
        m[id] = (m[id] ?? 0) + 1;
      }
    }
    return _counts = m;
  }

  List<Piece>? _pieces;
  List<Piece> get pieces {
    if (_pieces != null) return _pieces!;
    final today = todayISO();
    final last = lastWorn;
    return _pieces = itemsNewestFirst
        .map(
          (it) => itemPiece(it, last[it.id] ?? daysBetween(todayISO(DateTime.fromMillisecondsSinceEpoch(it.createdAt)), today) + 30, !last.containsKey(it.id)),
        )
        .toList();
  }

  /// Outfits the user asked not to see again (owned piece keys, sorted, joined).
  static String outfitKey(Iterable<String> keys) => (keys.where((k) => !k.startsWith('p:')).toList()..sort()).join('|');
  Set<String> get hiddenOutfits => setting<List<String>>('hiddenOutfits', []).toSet();
  void hideOutfit(Iterable<String> keys, bool hide) {
    final h = hiddenOutfits;
    final k = outfitKey(keys);
    hide ? h.add(k) : h.remove(k);
    setSetting('hiddenOutfits', h.toList());
  }

  /// Pieces that can be suggested today (not in the wash).
  List<Piece> get available => pieces.where((p) => p.item?.inWash != true).toList();

  void setInWash(String id, bool v) {
    final it = item(id);
    if (it == null) return;
    it.inWash = v;
    _changed();
  }

  /// Item ids and catalog products ('p:' + id) to pieces.
  List<Piece> resolve(List<String> keys) {
    final out = <Piece>[];
    for (final k in keys) {
      if (k.startsWith('p:')) {
        final p = catalog?.product(k.substring(2));
        if (p != null) out.add(productPiece(p));
      } else {
        for (final p in pieces) {
          if (p.key == k) {
            out.add(p);
            break;
          }
        }
      }
    }
    return out;
  }

  // ------------------------------------------------------------ outfits & plans
  void saveOutfit(Outfit o) {
    outfits.removeWhere((x) => x.id == o.id);
    outfits.add(o);
    _changed();
  }

  /// The saved outfit made of these pieces, if there is one.
  Outfit? savedOutfit(Iterable<String> keys) {
    String all(Iterable<String> ks) => (ks.toList()..sort()).join('|'); // shop pieces count too
    final k = all(keys);
    if (k.isEmpty) return null;
    for (final o in outfits) {
      if (all(o.itemIds) == k) return o;
    }
    return null;
  }

  void deleteOutfit(String id) {
    outfits.removeWhere((x) => x.id == id);
    _changed();
  }

  void setPlan(Plan p) {
    plans[p.date] = p;
    _changed();
  }

  void clearPlan(String date) {
    plans.remove(date);
    _changed();
  }

  // ------------------------------------------------------------ wishlist & clicks
  void putWish(WishEntry w) {
    wishlist[w.productId] = w;
    _changed();
  }

  void removeWish(String productId) {
    wishlist.remove(productId);
    _changed();
  }

  void addClick(Click c) {
    clicks.add(c);
    if (clicks.length > 500) clicks.removeAt(0);
    _changed();
  }

  PendingPurchase? get pendingPurchase => PendingPurchase.fromJson(settings['pendingPurchase']);
  set pendingPurchase(PendingPurchase? p) => setSetting('pendingPurchase', p?.toJson());

  // ------------------------------------------------------------ outfit context
  OutfitContext get outfitContext {
    // a pick made on the Today card holds for that day only
    final occ = setting<String>('todayOccasionDate', '') == todayISO() ? setting<String>('todayOccasion', '') : '';
    final weekend = DateTime.now().weekday >= 6;
    final list = occasions;
    final chosen = occ.isNotEmpty
        ? occ
        : (weekend ? (list.contains('Weekend') ? 'Weekend' : (list.isNotEmpty ? list.first : 'Casual')) : (list.isNotEmpty ? list.first : 'Casual'));
    return OutfitContext(
      temp: weather?.temp ?? setting<double>('manualTemp', 28),
      rain: weather?.rain ?? 0,
      occasion: chosen,
      votes: setting<Map<String, int>>('votes', {}),
    );
  }

  // ------------------------------------------------------------ shop looks (background)
  final Map<String, List<Look>> _looks = {};
  final Map<String, List<Look>> _lastLooks = {};
  final Set<String> _looksBusy = {};

  /// Shop-a-look suggestions for these occasions. Worked out in a background isolate and
  /// cached; returns the last result (or null) while a fresh one is being computed.
  List<Look>? looksFor(List<String> occasions) {
    final c = catalog;
    if (c == null) return null;
    final ctx = outfitContext;
    final occ = occasions.join(',');
    final key = '$_version|$occ|${ctx.temp.round()}|${ctx.rain > 0.5}';
    final hit = _looks[key];
    if (hit != null) return hit;
    if (_looksBusy.add(key)) {
      _looksJob(available, shopProducts, ctx, occasions).then(
        (l) {
          _looksBusy.remove(key);
          if (_looks.length > 8) _looks.remove(_looks.keys.first);
          _looks[key] = l;
          _lastLooks[occ] = l;
          notifyListeners();
        },
        onError: (Object e) {
          _looksBusy.remove(key);
          debugPrint('Looks failed: $e');
        },
      );
    }
    return _lastLooks[occ];
  }

  /// Stores picked in onboarding (empty = any store).
  List<String> get likedStores => setting<List<String>>('stores', []);

  /// Products for suggestions: within the usual spend (budget chosen in onboarding, with some
  /// slack) and sold by a liked store. Falls back to the whole catalog when too few fit.
  List<Product> get shopProducts {
    final c = catalog;
    if (c == null) return const [];
    final budget = setting<int>('budget', 1);
    final cap = budget == 0 ? 1500 : (budget == 1 ? 4500 : 1 << 30);
    final liked = likedStores;
    // never suggest what is already in the closet (same kind and colour, or bought from it)
    final fresh = c.products.where((p) => ownedTwin(p, items) == null).toList();
    final fit = fresh.where((p) {
      final offers = liked.isEmpty ? p.offers : p.offers.where((o) => liked.contains(o.store)).toList();
      return offers.isNotEmpty && offers.map((o) => o.price).reduce(math.min) <= cap;
    }).toList();
    return fit.length >= 10 ? fit : fresh;
  }

  // ------------------------------------------------------------ catalog
  /// The built-in sample shop (assets/catalog.json), whatever feed the shop shows: the sample
  /// closet is made from its pieces.
  Future<Catalog> sampleCatalog() async => Catalog.fromJson(jsonDecode(await rootBundle.loadString('assets/catalog.json')) as Map<String, dynamic>);

  /// The product feed this build uses when none is set in Settings: given at build time
  /// (`--dart-define=FEED_URL=https://…/catalog.json`); empty means the built-in sample.
  static const defaultFeedUrl = String.fromEnvironment('FEED_URL');

  Future<Catalog?> loadCatalog({bool force = false}) async {
    if (catalog != null && !force) return catalog;
    // a feed set in Settings, else the one this build was made with (FEED_URL: the daily feed of
    // real products from tool/feed), else the built-in sample
    final set = setting<String>('catalogUrl', '');
    final custom = set.isNotEmpty ? set : defaultFeedUrl;
    Future<Map<String, dynamic>> builtIn() async => jsonDecode(await rootBundle.loadString('assets/catalog.json')) as Map<String, dynamic>;
    void use(Map<String, dynamic> j) {
      catalog = Catalog.fromJson(j);
      currencyCode = catalog!.currency.toUpperCase();
    }

    try {
      if (custom.isNotEmpty) {
        final r = await http.get(Uri.parse(custom)).timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        use(j);
        // the last good copy, for offline starts — its own file (with the URL it came from), so saving
        // the closet stays quick; failing to keep it never undoes the fresh load
        try {
          await storage.writeBlob(catalogCacheKey, Uint8List.fromList(utf8.encode(jsonEncode({'url': custom, 'feed': j}))));
          settings.remove('catalogCache');
          settings['catalogCacheUrl'] = custom;
          _changed();
        } catch (e) {
          debugPrint('Feed copy not saved: $e');
        }
      } else {
        use(await builtIn());
        _dropFeedCopy();
      }
      catalogError = '';
    } catch (e) {
      // the last good copy of this same feed, else the built-in catalog — and say so
      // older versions kept the copy in the settings (a copy without a URL counts as this feed's)
      Object? cached = (settings['catalogCacheUrl'] ?? custom) == custom ? settings['catalogCache'] : null;
      try {
        final b = await storage.readBlob(catalogCacheKey);
        final m = b == null ? null : jsonDecode(utf8.decode(b));
        if (m is Map && m['url'] == custom) cached = m['feed'];
      } catch (_) {}
      try {
        if (custom.isNotEmpty && cached is Map) {
          use(Map<String, dynamic>.from(cached));
          catalogError = 'Your product feed is offline — showing the last saved copy';
        } else if (custom.isNotEmpty) {
          use(await builtIn());
          catalogError = 'Could not load your product feed — showing the sample catalog';
        } else {
          catalogError = 'Shop is offline';
        }
      } catch (_) {
        catalogError = 'Shop is offline';
      }
    }
    _changed(save: false);
    return catalog;
  }

  /// Using the built-in catalog again: the custom feed's copy isn't needed.
  void _dropFeedCopy() {
    if (settings.remove('catalogCacheUrl') != null || settings.remove('catalogCache') != null) _changed();
    unawaited(storage.deleteBlob(catalogCacheKey).catchError((_) {}));
  }

  /// Space the photos take (the saved product feed is not a photo).
  Future<int> photoBytes() async {
    final all = await storage.usage();
    final feed = (await storage.readBlob(catalogCacheKey))?.length ?? 0;
    return all - feed;
  }

  // ------------------------------------------------------------ weather
  int _weatherAsk = 0;
  Future<void> refreshWeather({bool force = false}) async {
    final ask = ++_weatherAsk;
    final w = await getWeather(this, force: force);
    if (ask != _weatherAsk) return; // the place or temperature changed while this was loading
    weather = w;
    _changed(save: false);
  }

  // ------------------------------------------------------------ backup
  Future<Uint8List> exportAll() async {
    final j = toJson();
    final blobs = <String, String>{};
    for (final k in <String>{
      for (final it in items) ...[?it.image, ?it.srcCrop],
      ..._lookAndBodyImages,
    }) {
      final b = await blob(k);
      if (b != null) blobs[k] = base64Encode(b);
    }
    j['exportedAt'] = DateTime.now().toIso8601String();
    j['blobs'] = blobs;
    return Uint8List.fromList(utf8.encode(jsonEncode(j)));
  }

  /// A backup file the user can keep: a .zip on the phone (streamed), one JSON file elsewhere.
  /// Returns (path, null) or (null, bytes).
  Future<(String?, Uint8List?)> exportBackup() async {
    final keys = <String>{
      for (final it in items) ...[?it.image, ?it.srcCrop],
      ..._lookAndBodyImages,
    }.toList();
    final path = await storage.exportZip('fitted-closet-${todayISO()}.zip', jsonEncode({...toJson(), 'exportedAt': DateTime.now().toIso8601String()}), keys);
    if (path != null) return (path, null);
    return (null, await exportAll());
  }

  /// Restore from a .zip backup (by path) or a JSON backup (bytes) — including backups from the
  /// web version of Fitted, whose images are embedded as data URLs.
  Future<void> importBackup({String? path, Uint8List? bytes}) async {
    final head = bytes ?? Uint8List(0);
    final isZip = (path != null && path.toLowerCase().endsWith('.zip')) || (head.length > 1 && head[0] == 0x50 && head[1] == 0x4B);
    if (isZip) {
      if (path == null) throw const FormatException('Open the backup from a file on this phone');
      final db = await storage.importZip(path);
      if (db == null) throw const FormatException('Not a Fitted backup file');
      await importAll(Uint8List.fromList(utf8.encode(db)));
      return;
    }
    await importAll(bytes!);
  }

  Future<void> importAll(Uint8List bytes) async {
    final j = jsonDecode(utf8.decode(bytes));
    if (j is! Map || j['app'] != 'fitted') throw const FormatException('Not a Fitted backup file');
    final blobs = (j['blobs'] as Map?) ?? {};
    for (final e in blobs.entries) {
      final b = base64Decode(e.value as String);
      await storage.writeBlob(e.key as String, b);
      _cacheBlob(e.key as String, b);
    }
    // web-version backups: settings as a list of {key, value}; images as data URLs
    if (j['settings'] is List) {
      j['settings'] = {for (final x in j['settings'] as List) (x as Map)['key']: x['value']};
    }
    for (final it in (j['items'] as List?) ?? const []) {
      final m = it as Map;
      for (final k in ['image', 'srcCrop']) {
        final v = m[k];
        if (v is String && v.startsWith('data:')) {
          final data = base64Decode(v.substring(v.indexOf(',') + 1));
          final key = '${uid()}.${v.startsWith('data:image/png') ? 'png' : 'jpg'}';
          await storage.writeBlob(key, data);
          _cacheBlob(key, data);
          m[k] = key;
        } else if (v is! String) {
          m.remove(k);
        }
      }
    }
    final keep = settings;
    _fromJson(Map<String, dynamic>.from(j));
    settings = {...keep, ...settings};
    // the restored pieces' straight-photo verdicts may be from an older check: work them out
    // again (recheckStraight, at the next start or right after the restore)
    settings.remove('straightCheck');
    _changed();
    await flush();
  }

  Future<void> deleteAll() async {
    await storage.wipe();
    items = [];
    wears = [];
    outfits = [];
    plans = {};
    wishlist = {};
    clicks = [];
    looks = [];
    settings = {};
    _blobCache.clear();
    _blobBytes = 0;
    _changed();
    await flush();
  }
}

Future<List<Look>> _looksJob(List<Piece> pieces, List<Product> products, OutfitContext ctx, List<String> occasions) =>
    kIsWeb ? Future(() => buildLooks(pieces, products, ctx, occasions)) : Isolate.run(() => buildLooks(pieces, products, ctx, occasions));
