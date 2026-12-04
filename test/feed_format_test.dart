import 'dart:convert';
import 'dart:io';

import 'package:fitted/main.dart';
import 'package:fitted/models.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/onboarding.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

/// The feed tool/feed/build_feed.py writes from its sample store feeds (its own test keeps this
/// file up to date): the app must read it as it reads its built-in sample.
Map<String, dynamic> _sample() => jsonDecode(File('test/fixtures/feed_sample.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('the feed built from the stores\' product files is read like the built-in one', () {
    final c = Catalog.fromJson(_sample());
    expect(c.currency, 'INR');
    expect(c.stores.keys, containsAll(['Myntra', 'Ajio', 'Flipkart']));
    expect(c.products.length, greaterThanOrEqualTo(10));
    for (final p in c.products) {
      expect(p.image, startsWith('https://')); // a real picture: it can be shown, and tried on
      expect(p.offers, hasLength(1)); // (one store sells each listing)
      expect(stylesByCategory[p.category], anyOf(contains(p.style), isNull, isEmpty), reason: p.title);
    }
    final tee = c.product('myntra-myn-1')!;
    expect((tee.category, tee.style, tee.colourName, tee.offers.single.price, tee.wasPrice), (Category.top, 'tee', 'Navy', 549, 999));
  });

  testWidgets('a product sold by one store says who sells it, without comparing or a delivery line it does not have', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      await seedSample(s);
    });
    s.setSetting('onboarded', true);
    s.catalog = Catalog.fromJson(_sample());
    await t.pumpWidget(FittedApp(store: s));
    await settle(t);
    navigatorKey.currentState!.pushNamed('/product/ajio-1396b5e206e8'); // Lee Cooper jeans, Ajio only
    await settle(t);
    expect(find.text('Sold by'), findsOneWidget);
    expect(find.textContaining('Compare'), findsNothing);
    expect(find.text('Lowest price'), findsNothing);
    expect(find.text('Ajio'), findsWidgets);
    await t.runAsync(s.flush);
  });

  testWidgets('with a real feed in the shop, "Explore with sample clothes" still gives the sample closet', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      s.catalog = Catalog.fromJson(_sample()); // (the shop shows the stores' products)
      expect(await seedSample(s), greaterThanOrEqualTo(10));
    });
    expect(s.items.length, greaterThanOrEqualTo(10));
    await t.runAsync(s.flush);
  });
}
