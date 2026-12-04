import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/engine/colors.dart';
import 'package:fitted/engine/imageops.dart';
import 'package:fitted/logic/outfits.dart';
import 'package:fitted/logic/shop.dart';
import 'package:fitted/models.dart';
import 'package:fitted/screens/import.dart' show similarItem, cutoutErrorMessage, defaultName;
import 'package:fitted/screens/item.dart' show lookAlikes;
import 'package:fitted/screens/onboarding.dart' show seedSample;
import 'package:fitted/store/app_store.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:fitted/store/storage.dart';
import 'package:flutter_test/flutter_test.dart';

Item item(String id, Category c, String colour, {List<String> occ = const [], int warmth = 1}) {
  final p = palette.firstWhere((x) => x.name == colour);
  return Item(
    id: id,
    createdAt: 0,
    name: '$colour ${c.name}',
    category: c,
    colours: [colourInfoOf(colourOf(name: p.name, hex: p.hex))],
    occasions: occ,
    warmth: warmth,
  );
}

class MemStorage implements Storage {
  String? db;
  final blobs = <String, Uint8List>{};
  @override
  Future<String?> readDb() async => db;
  @override
  Future<void> keepBrokenDb() async => broken = db;
  String? broken;
  @override
  Future<void> writeDb(String json) async => db = json;
  @override
  Future<Uint8List?> readBlob(String key) async => blobs[key];
  @override
  Future<void> writeBlob(String key, Uint8List bytes) async => blobs[key] = bytes;
  @override
  Future<void> deleteBlob(String key) async => blobs.remove(key);
  @override
  Future<void> wipe() async {
    db = null;
    blobs.clear();
  }

  @override
  Future<String?> exportFile(String name, Uint8List bytes) async => null;
  @override
  Future<String?> exportZip(String name, String dbJson, List<String> blobKeys) async => null;
  @override
  Future<String?> importZip(String path) async => null;
  @override
  Future<List<String>> blobKeys() async => blobs.keys.toList();
  @override
  Future<int> usage() async => blobs.values.fold<int>(0, (a, b) => a + b.length);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ctx = OutfitContext(temp: 28, rain: 0, occasion: 'Office');

  test('colour names', () {
    expect(nameColour(hexToLab('#23304f')).name, 'Navy');
    expect(nameColour(rgbToLab(250, 250, 248)).name, 'White');
    expect(nameColour(rgbToLab(210, 45, 40)).name, 'Red');
  });

  test('colour relations', () {
    Colour c(String n) => colourOf(name: n, hex: palette.firstWhere((p) => p.name == n).hex);
    expect(relate(c('Navy'), c('Beige')).relation, Relation.neutral);
    expect(relate(c('Red'), c('Navy')).relation, Relation.accent);
    expect(relate(c('Black'), c('Black')).relation, Relation.tonal);
    expect(relate(c('Red'), c('Green')).score, lessThan(0.8));
  });

  test('outfits come with four reasons and prefer accent-on-neutral', () {
    final pieces = [
      itemPiece(item('t1', Category.top, 'Red', occ: ['Office'])),
      itemPiece(item('t2', Category.top, 'Purple', occ: ['Office'])),
      itemPiece(item('b1', Category.bottom, 'Navy', occ: ['Office'])),
      itemPiece(item('b2', Category.bottom, 'Orange', occ: ['Office'])),
      itemPiece(item('s1', Category.shoes, 'White')),
    ];
    final out = generate(pieces, ctx);
    expect(out, isNotEmpty);
    expect(out.first.reasons.map((r) => r.key), ['colour', 'weather', 'occasion', 'rotation']);
    expect(out.first.pieces.map((p) => p.key), containsAll(['b1', 's1']));
    expect(out.first.parts.keys, containsAll(['colour', 'weather', 'occasion', 'rotation']));
  });

  test('cold weather adds a layer, warm weather skips it', () {
    final pieces = [
      itemPiece(item('t', Category.top, 'White')),
      itemPiece(item('b', Category.bottom, 'Denim')),
      itemPiece(item('o', Category.outer, 'Camel', warmth: 2)),
    ];
    expect(generate(pieces, ctx.copyWith(temp: 10)).first.layers.outer?.key, 'o');
    final warm = generate(pieces, ctx).first;
    expect(warm.layers.outer, isNull);
    expect(warm.layers.skippedOuter, 'too warm today');
  });

  test('votes nudge the colour score', () {
    final pieces = [itemPiece(item('t', Category.top, 'White')), itemPiece(item('b', Category.bottom, 'Navy'))];
    final base = scoreOutfit(pieces, ctx).score;
    final liked = scoreOutfit(pieces, const OutfitContext(temp: 28, rain: 0, occasion: 'Office', votes: {'neutral': 3})).score;
    expect(liked, greaterThan(base));
  });

  test('affiliate links and rupees', () {
    final c = Catalog('INR', '', {'Shop': StoreInfo('{url}?ref={tag}', 'my tag', '')}, []);
    expect(affiliateUrl(c, Offer('Shop', 999, 'https://example.com/p', '')), 'https://example.com/p?ref=my%20tag');
    expect(affiliateUrl(c, Offer('Other', 999, 'https://example.com/q', '')), 'https://example.com/q');
    expect(money(999), '₹999');
    expect(money(123456), '₹1,23,456');
    expect(money(1529), '₹1,529');
    currencyCode = 'USD';
    expect(money(123456), r'$123,456');
    currencyCode = 'GBP';
    expect(money(999), '£999');
    currencyCode = 'INR';
  });

  test('shop looks use owned pieces and only buy what is missing', () async {
    final cat = Catalog.fromJson(jsonDecode(await File('assets/catalog.json').readAsString()) as Map<String, dynamic>);
    final closet = [
      itemPiece(item('t', Category.top, 'White', occ: ['Office'])),
      itemPiece(item('b', Category.bottom, 'Navy', occ: ['Office'])),
    ];
    final looks = buildLooks(closet, cat.products, ctx, ['Office']);
    expect(looks, isNotEmpty);
    // looks built on your pieces come first; only what is missing is bought
    expect(looks.first.owned, isNotEmpty);
    for (final l in looks) {
      expect(l.missing.every((p) => !p.owned), isTrue);
      expect(l.missing, isNotEmpty);
    }
    expect(fitsCount(cat.products.first, closet), greaterThanOrEqualTo(0));
  });

  test('shop looks: an empty closet (or one of only shoes and bags) still gets combinations from the shop', () async {
    final cat = Catalog.fromJson(jsonDecode(await File('assets/catalog.json').readAsString()) as Map<String, dynamic>);
    for (final closet in [<Piece>[], [itemPiece(item('s', Category.shoes, 'White', occ: ['Office', 'Weekend']))]]) {
      final looks = buildLooks(closet, cat.products, ctx, ['Office', 'Weekend']);
      expect(looks.length, greaterThanOrEqualTo(4), reason: '${closet.length} pieces');
      for (final l in looks) {
        // a whole outfit: something for the body, and its price
        expect(l.outfit.pieces.any((p) => p.category == Category.top || p.category == Category.dress), isTrue);
        expect(l.total, greaterThan(0));
      }
      // (different looks, not the same one again)
      expect(looks.map((l) => l.id).toSet().length, looks.length);
    }
  });

  test('store: wear log, backup and restore', () async {
    final mem = MemStorage();
    final s = AppStore(storage: mem);
    await s.load();
    final png = await s.putBlob(Uint8List.fromList([1, 2, 3]), 'png');
    final it = item('x', Category.top, 'Navy')..image = png;
    s.putItems([it]);
    s.logWear(['x']);
    expect(s.wearCounts['x'], 1);
    expect(s.lastWorn['x'], 0);
    final backup = await s.exportAll();
    await s.deleteAll();
    expect(s.items, isEmpty);
    await s.importAll(backup);
    expect(s.item('x')?.name, 'Navy top');
    expect(await s.blob(png), [1, 2, 3]);
    expect(s.wearCounts['x'], 1);
  });

  test('big closets: the best pair is found even late in the list', () {
    final pieces = <Piece>[
      for (var k = 0; k < 40; k++) itemPiece(item('t$k', Category.top, 'Red')),
      for (var k = 0; k < 40; k++) itemPiece(item('b$k', Category.bottom, 'Green')),
      itemPiece(item('tLast', Category.top, 'White')),
      itemPiece(item('bLast', Category.bottom, 'Navy')),
    ];
    final sw = Stopwatch()..start();
    final out = generate(pieces, ctx);
    expect(out.first.pieces.map((p) => p.key), contains('tLast'));
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });

  test('duplicate hint on import', () {
    final a = item('a', Category.top, 'Navy')..image = 'x.png';
    a.colours = [...a.colours, colourInfoOf(colourOf(name: 'Black', hex: '#1c1c1f'), 0.2)];
    expect(similarItem([a], Category.top, ['Navy', 'Black'])?.id, 'a');
    expect(similarItem([a], Category.top, ['Navy']), isNotNull);
    expect(similarItem([a], Category.bottom, ['Navy', 'Black']), isNull);
    expect(similarItem([a], Category.top, ['Red']), isNull);
  });

  test('pieces in the wash are left out of picks but stay in the closet', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    s.putItems([item('t', Category.top, 'White'), item('b', Category.bottom, 'Navy'), item('b2', Category.bottom, 'Beige')]);
    s.setInWash('b', true);
    expect(s.available.map((p) => p.key), isNot(contains('b')));
    expect(s.pieces.map((p) => p.key), contains('b'));
    expect(generate(s.available, ctx).every((o) => o.pieces.every((p) => p.key != 'b')), isTrue);
    expect(Item.fromJson(s.item('b')!.toJson()).inWash, isTrue);
  });

  test('trip packing reuses pieces', () {
    final pieces = [
      for (final c in ['White', 'Navy', 'Red', 'Beige']) itemPiece(item('t$c', Category.top, c)),
      for (final c in ['Denim', 'Black', 'Olive']) itemPiece(item('b$c', Category.bottom, c)),
      itemPiece(item('s', Category.shoes, 'White')),
    ];
    final t = planTrip(pieces, ctx, 5);
    expect(t.days.length, 5);
    expect(t.pack.length, lessThan(pieces.length));
    for (var i = 1; i < t.days.length; i++) {
      expect(t.days[i].pieces.map((p) => p.key).join(), isNot(t.days[i - 1].pieces.map((p) => p.key).join()));
    }
    expect(t.days.expand((o) => o.pieces).every((p) => t.pack.contains(p)), isTrue);
    // variety: at least three different looks over five days
    expect(t.days.map((o) => o.pieces.map((p) => p.key).join()).toSet().length, greaterThanOrEqualTo(3));
  });

  test('relateScore matches relate', () {
    for (final a in palette) {
      for (final b in palette) {
        final ca = colourOf(name: a.name, hex: a.hex), cb = colourOf(name: b.name, hex: b.hex);
        expect(relateScore(ca, cb), relate(ca, cb).score, reason: '${a.name}/${b.name}');
      }
    }
  });

  test('quickScore equals scoreOutfit', () {
    final ps = [
      itemPiece(item('t', Category.top, 'Red', occ: ['Office']), 3),
      itemPiece(item('b', Category.bottom, 'Navy'), 12),
      itemPiece(item('s', Category.shoes, 'White')),
      itemPiece(item('o', Category.outer, 'Camel', warmth: 2), 40),
    ];
    for (final c in [
      ctx,
      ctx.copyWith(temp: 9),
      const OutfitContext(temp: 16, rain: 0.8, occasion: 'Weekend', votes: {'accent': 2}),
    ]) {
      expect(quickScore(ps, c), closeTo(scoreOutfit(ps, c).score, 1e-9));
      expect(quickScore(ps.sublist(0, 2), c), closeTo(scoreOutfit(ps.sublist(0, 2), c).score, 1e-9));
    }
  });

  test('two patterns are marked down, one pattern is called out', () {
    Piece pc(String id, Category c, String col, {bool pat = false}) => itemPiece(item(id, c, col)..patterned = pat);
    final plain = [pc('t', Category.top, 'Navy', pat: true), pc('b', Category.bottom, 'Beige')];
    final busy = [pc('t', Category.top, 'Navy', pat: true), pc('b', Category.bottom, 'Beige', pat: true)];
    expect(scoreOutfit(busy, ctx).score, lessThan(scoreOutfit(plain, ctx).score));
    expect(scoreOutfit(busy, ctx).reason('colour'), contains('two patterns'));
    expect(scoreOutfit(plain, ctx).reason('colour'), contains('stand out'));
    expect(quickScore(busy, ctx), closeTo(scoreOutfit(busy, ctx).score, 1e-9));
    expect(Item.fromJson((item('z', Category.top, 'Red')..patterned = true).toJson()).patterned, isTrue);
  });

  test('a matching accessory joins the outfit, a clashing one does not', () {
    final ps = [
      itemPiece(item('t', Category.top, 'White')),
      itemPiece(item('b', Category.bottom, 'Navy')),
      itemPiece(item('bag', Category.accessory, 'Camel')),
    ];
    expect(generate(ps, ctx).first.pieces.map((p) => p.key), contains('bag'));
    expect(generate(ps, ctx).first.reason('colour'), contains('camel accessory finishes it'));
    final clash = [
      itemPiece(item('t', Category.top, 'Red')),
      itemPiece(item('b', Category.bottom, 'Green')),
      itemPiece(item('bag', Category.accessory, 'Purple')),
    ];
    expect(generate(clash, ctx).first.pieces.map((p) => p.key), isNot(contains('bag')));
  });

  test('out-of-season pieces are marked down and named', () {
    final coat = itemPiece(item('c', Category.top, 'Camel')..seasons = ['Winter']);
    final tee = itemPiece(item('t', Category.top, 'White')..seasons = ['Summer']);
    final jeans = itemPiece(item('b', Category.bottom, 'Denim'));
    final hot = ctx.copyWith(temp: 32);
    expect(scoreOutfit([coat, jeans], hot).score, lessThan(scoreOutfit([tee, jeans], hot).score));
    expect(scoreOutfit([coat, jeans], hot).reason('weather'), contains('winter piece'));
    expect(quickScore([coat, jeans], hot), closeTo(scoreOutfit([coat, jeans], hot).score, 1e-9));
    expect(offSeason([coat, jeans], ctx.copyWith(temp: 19)), isEmpty);
  });

  test('cutout errors in plain words', () {
    expect(cutoutErrorMessage(Exception('x'), modelsReady: false), contains('models could not start'));
    expect(cutoutErrorMessage(Exception('Failed to decode image'), modelsReady: true), contains('could not be opened'));
    expect(cutoutErrorMessage(Exception('std::bad_alloc'), modelsReady: true), contains('out of memory'));
  });

  test('default names', () {
    expect(defaultName(Category.top, ['Navy', 'Black']), 'Navy top');
    expect(defaultName(Category.bottom, ['Black', 'Beige'], patterned: true), 'Black & beige print bottoms');
    expect(defaultName(Category.dress, []), 'Dress');
    expect(defaultName(Category.bottom, ['Black', 'Beige'], patterned: true, style: 'skirt'), 'Black & beige print skirt');
  });

  test('hidden outfits', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    s.hideOutfit(['b', 'a', 'p:x'], true);
    expect(s.hiddenOutfits, {'a|b'});
    expect(AppStore.outfitKey(['a', 'b']), 'a|b');
    s.hideOutfit(['a', 'b'], false);
    expect(s.hiddenOutfits, isEmpty);
  });

  test('plan a week: no repeats, no piece two days running', () {
    final pieces = [
      for (final c in ['White', 'Navy', 'Red', 'Beige', 'Black']) itemPiece(item('t$c', Category.top, c)),
      for (final c in ['Denim', 'Black', 'Olive', 'Beige']) itemPiece(item('b$c', Category.bottom, c)),
      itemPiece(item('s', Category.shoes, 'White')),
    ];
    final days = List.generate(7, (i) => ctx.copyWith(temp: 20.0 + i, occasion: i >= 5 ? 'Weekend' : 'Office'));
    final week = planWeek(pieces, days);
    expect(week.whereType<ScoredOutfit>().length, 7);
    final keys = week.map((o) => (o!.pieces.map((p) => p.key).toList()..sort()).join('|')).toList();
    expect(keys.toSet().length, 7);
    for (var i = 1; i < 7; i++) {
      final a = week[i - 1]!.pieces.where((p) => p.category != Category.shoes).map((p) => p.key).toSet();
      final b = week[i]!.pieces.where((p) => p.category != Category.shoes).map((p) => p.key).toSet();
      expect(a.intersection(b), isEmpty, reason: 'day $i');
    }
  });

  test('small closets: every combination is offered, varied ones first', () {
    final pieces = [
      for (final c in ['White', 'Navy', 'Black', 'Camel']) itemPiece(item('t$c', Category.top, c)),
      for (final c in ['Denim', 'Beige', 'Charcoal', 'Olive']) itemPiece(item('b$c', Category.bottom, c)),
    ];
    final out = generate(pieces, ctx);
    expect(out.length, 16);
    for (final b in ['bDenim', 'bBeige', 'bCharcoal', 'bOlive']) {
      expect(out.where((o) => o.pieces.any((p) => p.key == b)), isNotEmpty, reason: b);
    }
    // the first eight never repeat a top or bottom more than twice
    final head = out.take(8).expand((o) => o.pieces.map((p) => p.key)).toList();
    for (final k in head.toSet()) {
      expect(head.where((x) => x == k).length, lessThanOrEqualTo(2));
    }
  });

  test('outfits with a jacket on a hot day, or the second-best shoes', () {
    final jacket = itemPiece(item('j', Category.outer, 'Denim', warmth: 2));
    final loafers = itemPiece(item('l', Category.shoes, 'Brown'));
    final pieces = [
      itemPiece(item('t', Category.top, 'White')),
      itemPiece(item('b', Category.bottom, 'Beige')),
      itemPiece(item('s', Category.shoes, 'White')),
      jacket,
      loafers,
    ];
    final hot = ctx.copyWith(temp: 30);
    expect(generate(pieces, hot).any((o) => o.pieces.contains(jacket)), isFalse);
    expect(outfitsWith(jacket, pieces, hot), isNotEmpty);
    expect(outfitsWith(jacket, pieces, hot).every((o) => o.pieces.contains(jacket)), isTrue);
    expect(outfitsWith(loafers, pieces, hot).first.pieces.where((p) => p.category == Category.shoes).single, loafers);
    expect(outfitsWith(pieces.first, pieces, hot).every((o) => o.pieces.contains(pieces.first)), isTrue);
  });

  test('plan a week around days already planned', () {
    final pieces = [
      for (final c in ['White', 'Navy', 'Red']) itemPiece(item('t$c', Category.top, c)),
      for (final c in ['Denim', 'Black', 'Olive']) itemPiece(item('b$c', Category.bottom, c)),
    ];
    final days = List.generate(3, (i) => ctx);
    final week = planWeek(
      pieces,
      days,
      fixed: {
        1: ['tWhite', 'bDenim'],
      },
    );
    expect(week[1], isNull);
    for (final d in [0, 2]) {
      final keys = week[d]!.pieces.map((p) => p.key);
      expect(keys, isNot(contains('tWhite')), reason: 'day $d is next to the planned day');
      expect(keys, isNot(contains('bDenim')), reason: 'day $d is next to the planned day');
    }
  });

  test('shop respects budget and favourite stores, with a fallback', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    await s.loadCatalog();
    final all = s.catalog!.products.length;
    s.setSetting('budget', 0);
    expect(s.shopProducts.every((p) => p.offers.map((o) => o.price).reduce((a, b) => a < b ? a : b) <= 1500) || s.shopProducts.length == all, isTrue);
    s.setSetting('budget', 2);
    s.setSetting('stores', ['Northline']);
    expect(s.shopProducts.every((p) => p.offers.any((o) => o.store == 'Northline')), isTrue);
    s.setSetting('stores', ['No such store']);
    expect(s.shopProducts.length, all); // nothing fits: fall back to everything
  });

  test('dates', () {
    expect(addDays('2026-02-28', 1), '2026-03-01');
    expect(daysBetween('2026-11-10', '2026-11-16'), 6);
  });

  test('deleting a piece updates plans and saved outfits; undo puts them back', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    s.putItems([item('t', Category.top, 'White'), item('b', Category.bottom, 'Navy'), item('sh', Category.shoes, 'Black')]);
    s.setPlan(Plan('2026-11-20', ['t', 'b', 'sh'], 'Office'));
    s.saveOutfit(Outfit(id: 'o1', name: 'x', itemIds: ['t', 'b', 'sh'], createdAt: 1));
    final shoes = s.deleteItem('sh')!;
    expect(s.plans['2026-11-20']!.itemIds, ['t', 'b']);
    expect(s.outfits.single.itemIds, ['t', 'b']);
    final top = s.deleteItem('t')!; // no top left: plan and outfit go
    expect(s.plans, isEmpty);
    expect(s.outfits, isEmpty);
    s.putItems([shoes, top]);
    expect(s.plans['2026-11-20']!.itemIds.toSet(), {'t', 'b', 'sh'});
    expect(s.outfits.single.itemIds.toSet(), {'t', 'b', 'sh'});
    // the wear log never records pieces that are gone
    s.deleteItem('b');
    s.logWear(['t', 'b']);
    expect(s.wearOn(todayISO())!.itemIds, ['t']);
    // saving the same outfit is recognised
    expect(s.savedOutfit(['sh', 't'])?.id, 'o1');
    expect(s.savedOutfit(['sh', 't', 'p:x']), isNull); // a look with a shop piece is a different outfit
    // a shop top the catalog can't find right now still counts as the outfit's top
    s.saveOutfit(Outfit(id: 'o2', name: 'y', itemIds: ['p:gone', 'sh'], createdAt: 2));
    final sh = s.deleteItem('sh')!;
    expect(s.outfits.map((o) => o.id), contains('o2'));
    s.putItems([sh]);
  });

  test('the occasion picked for today does not stick to the next day', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    s.setSetting('todayOccasionDate', todayISO());
    s.setSetting('todayOccasion', 'Gym');
    expect(s.outfitContext.occasion, 'Gym');
    s.setSetting('todayOccasionDate', addDays(todayISO(), -1));
    expect(s.outfitContext.occasion, isNot('Gym'));
  });

  test('rotation reason: new pieces and pieces worn today', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final t = item('t', Category.top, 'White'), b = item('b', Category.bottom, 'Navy');
    s.putItems([t, b]);
    String why() => scoreOutfit(s.resolve(['t', 'b']), ctx).reasons.firstWhere((r) => r.key == 'rotation').text;
    expect(why(), contains('first outing'));
    s.logWear(['t', 'b']);
    expect(why(), contains('today'));
  });

  test('plural names read as plural', () {
    for (final n in ['Charcoal tailored trousers', 'White leather sneakers', 'Denim straight jeans', 'Brown suede loafers']) {
      expect(isPluralName(n), isTrue, reason: n);
    }
    for (final n in ['Navy shirt dress', 'Tan leather tote', 'Navy piqué polo', 'Grey hoodie', 'Wool blouse', 'Linen bus']) {
      expect(isPluralName(n), isFalse, reason: n);
    }
  });

  test('weather text follows how warm the outfit is', () {
    final sweater = itemPiece(item('sw', Category.top, 'Camel', warmth: 2)), chinos = itemPiece(item('c', Category.bottom, 'Beige'));
    String w(double temp) => scoreOutfit([sweater, chinos], ctx.copyWith(temp: temp)).reasons.firstWhere((r) => r.key == 'weather').text;
    expect(w(16), contains('warm enough on its own'));
    expect(w(28), contains('may feel warm'));
    expect(w(10), contains('you may want a layer'));
  });

  test('custom feed offline: the saved copy (its own file) is used and the shop says so', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final feed = jsonDecode(await rootBundle.loadString('assets/catalog.json')) as Map<String, dynamic>;
    (feed['products'] as List).removeRange(3, (feed['products'] as List).length);
    await s.storage.writeBlob(AppStore.catalogCacheKey, Uint8List.fromList(utf8.encode(jsonEncode({'url': 'http://127.0.0.1:9/feed.json', 'feed': feed}))));
    s.settings['catalogUrl'] = 'http://127.0.0.1:9/feed.json';
    s.settings['catalogCacheUrl'] = 'http://127.0.0.1:9/feed.json';
    final c = await s.loadCatalog(force: true);
    expect(c!.products.length, 3);
    expect(s.catalogError, contains('last saved copy'));
    expect(s.toJson()['settings'], isNot(contains('catalogCache')));
    // a copy of another feed (e.g. after restoring a backup that points elsewhere) is not used
    s.settings['catalogUrl'] = 'http://127.0.0.1:9/other.json';
    final c2 = await s.loadCatalog(force: true);
    expect(c2!.products.length, greaterThan(3));
    expect(s.catalogError, contains('sample catalog'));
  });

  test('shop: a product that nearly duplicates an owned piece is spotted', () {
    final p = Product(
      id: 'x',
      title: 'Navy tee',
      style: 'tee',
      category: Category.top,
      colourName: 'Navy',
      colourHex: '#23304f',
      warmth: 1,
      occasions: const [],
      offers: const [],
    );
    final navyTee = item('a', Category.top, 'Navy')..style = 'tee';
    final navyShirt = item('b', Category.top, 'Navy')..style = 'shirt';
    final whiteTee = item('c', Category.top, 'White')..style = 'tee';
    expect(ownedTwin(p, [navyShirt, whiteTee]), isNull);
    expect(ownedTwin(p, [navyShirt, navyTee])?.id, 'a');
  });

  test('denim on denim in two washes is marked down and named; quick score agrees', () {
    Piece named(Item it, String name) => itemPiece(it..name = name);
    final tee = named(item('t', Category.top, 'White'), 'White tee');
    final jeans = named(item('j', Category.bottom, 'Light blue'), 'Light blue jeans');
    final jacket = named(item('k', Category.outer, 'Denim', warmth: 2), 'Denim jacket');
    final cold = ctx.copyWith(temp: 12);
    final o = scoreOutfit([tee, jeans, jacket], cold);
    expect(o.reasons.firstWhere((r) => r.key == 'colour').text, contains('two denim washes'));
    expect(quickScore([tee, jeans, jacket], cold), closeTo(o.score, 1e-9));
    final darkJeans = named(item('d', Category.bottom, 'Denim'), 'Dark jeans');
    expect(scoreOutfit([tee, darkJeans, jacket], cold).reasons.firstWhere((r) => r.key == 'colour').text, isNot(contains('denim washes')));
  });

  test('shorts on a cool day are marked down and named', () {
    final tee = itemPiece(item('t', Category.top, 'White', warmth: 2));
    final shorts = itemPiece(item('s', Category.bottom, 'Beige')..style = 'shorts');
    final chinos = itemPiece(item('c', Category.bottom, 'Beige')..style = 'chinos');
    final cool = ctx.copyWith(temp: 14);
    final a = scoreOutfit([tee, shorts], cool), b = scoreOutfit([tee, chinos], cool);
    expect(a.reasons.firstWhere((r) => r.key == 'weather').text, contains('bare legs'));
    expect(a.score, lessThan(b.score));
    expect(quickScore([tee, shorts], cool), closeTo(a.score, 1e-9));
    expect(scoreOutfit([tee, shorts], ctx.copyWith(temp: 28)).reasons.firstWhere((r) => r.key == 'weather').text, isNot(contains('bare legs')));
  });

  test('suede shoes on a rainy day are marked down and named', () {
    final tee = itemPiece(item('t', Category.top, 'White'));
    final chinos = itemPiece(item('c', Category.bottom, 'Navy'));
    final suede = itemPiece(item('s', Category.shoes, 'Brown')..name = 'Brown suede loafers');
    final leather = itemPiece(item('l', Category.shoes, 'Black')..name = 'Black leather boots');
    final rain = ctx.copyWith(rain: 1);
    final a = scoreOutfit([tee, chinos, suede], rain);
    expect(a.reasons.firstWhere((r) => r.key == 'weather').text, contains('won’t like the rain'));
    expect(quickScore([tee, chinos, suede], rain), closeTo(a.score, 1e-9));
    expect(scoreOutfit([tee, chinos, leather], rain).reasons.firstWhere((r) => r.key == 'weather').text, isNot(contains('won’t like')));
    expect(scoreOutfit([tee, chinos, suede], ctx).reasons.firstWhere((r) => r.key == 'weather').text, isNot(contains('won’t like')));
  });

  test('shop never suggests buying what the closet already has', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    await seedSample(s); // includes the tan leather tote (p044)
    await s.loadCatalog();
    expect(s.shopProducts.map((p) => p.id), isNot(contains('p044')));
    final looks = buildLooks(s.available, s.shopProducts, s.outfitContext, s.occasions);
    expect(looks.expand((l) => l.missing).map((p) => p.key), isNot(contains('p:p044')));
  });

  test('most versatile piece', () {
    final navy = itemPiece(item('n', Category.bottom, 'Navy'));
    final tops = [
      for (final c in ['White', 'Grey', 'Beige']) itemPiece(item(c, Category.top, c)),
    ];
    final red = itemPiece(item('r', Category.bottom, 'Red'));
    final v = mostVersatile([navy, red, ...tops])!;
    expect(v.$1.key, 'n');
    expect(v.$2, greaterThanOrEqualTo(3));
    expect(mostVersatile([navy]), isNull);
  });

  test('a blue top named after its colour is not denim; a denim jacket is', () {
    Piece named(Item it, String name) => itemPiece(it..name = name);
    expect(named(item('a', Category.top, 'Denim'), 'Denim top').denim, isFalse);
    expect(named(item('b', Category.outer, 'Denim', warmth: 2), 'Denim jacket').denim, isTrue);
    expect(named(item('c', Category.bottom, 'Light blue'), 'Light blue jeans').denim, isTrue);
    expect(named(item('d', Category.top, 'Navy'), 'Navy denim shirt').denim, isTrue);
  });

  test('shop: the bought item wins over an older look-alike', () {
    final p = Product(
      id: 'x',
      title: 'White tee',
      style: 'tee',
      category: Category.top,
      colourName: 'White',
      colourHex: '#f4f4f0',
      warmth: 1,
      occasions: const [],
      offers: const [],
    );
    final old = item('old', Category.top, 'White')..style = 'tee';
    final bought = item('new', Category.top, 'White')
      ..style = 'tee'
      ..productId = 'x';
    expect(ownedTwin(p, [old, bought])?.id, 'new');
  });

  test('images kept in memory stay under the budget, most recently used kept', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final keys = <String>[];
    for (var i = 0; i < 30; i++) {
      keys.add(await s.putBlob(Uint8List(4 * 1024 * 1024), 'png')); // 120 MB in all
    }
    expect(s.blobCacheBytes, lessThanOrEqualTo(48 * 1024 * 1024));
    expect(s.cachedBlob(keys.last), isNotNull);
    expect(s.cachedBlob(keys.first), isNull);
    expect(await s.blob(keys.first), isNotNull); // still on disk
  });

  test('a view over a bigger buffer is counted (and kept) at its real size', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final big = Uint8List(3 * 1024 * 1024);
    await s.putBlob(Uint8List.sublistView(big, 0, 1024 * 1024), 'jpg');
    expect(s.blobCacheBytes, 1024 * 1024);
  });

  test('item look-alikes: same kind and colour, and how this one compares', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final a = item('a', Category.top, 'Navy'), b = item('b', Category.top, 'Navy'), c = item('c', Category.top, 'Navy');
    final w = item('w', Category.top, 'White'), sh1 = item('s1', Category.shoes, 'White'), sh2 = item('s2', Category.shoes, 'White');
    s.putItems([a, b, c, w, sh1, sh2]);
    s.logWear(['b', 'c']);
    expect(lookAlikes(s, a), 'You have 2 other navy tops — this one is worn the least.');
    expect(lookAlikes(s, w), isNull);
    expect(lookAlikes(s, sh1), 'You have one other white pair of shoes.');
  });
}
