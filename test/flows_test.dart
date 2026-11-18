// End-to-end user flows with a fake cutout engine (the real one needs the phone's ONNX Runtime).
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction;

import 'package:fitted/engine/colors.dart';
import 'package:fitted/engine/engine.dart';
import 'package:fitted/logic/outfits.dart';
import 'package:fitted/main.dart';
import 'package:fitted/models.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/import.dart';
import 'package:fitted/screens/onboarding.dart';
import 'package:fitted/screens/outfits.dart';
import 'package:fitted/screens/shop.dart';
import 'package:fitted/store/app_store.dart';
import 'package:fitted/ui/theme.dart';
import 'package:fitted/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

Uint8List _png(int r, int g, int b) => im.encodePng(im.Image(width: 40, height: 48, numChannels: 4)..clear(im.ColorRgba8(r, g, b, 255)));

Future<AppStore> _app(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844) * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final s = AppStore(storage: MemStorage());
  await t.runAsync(() async {
    await s.load();
    await seedSample(s);
  });
  s.setSetting('onboarded', true);
  shellTab.value = 0;
  await t.pumpWidget(FittedApp(store: s));
  await settle(t);
  return s;
}

void main() {
  testWidgets('import: photo → cutouts → review → closet', (t) async {
    cutoutProcessor = (bytes, {onProgress}) async {
      onProgress?.call('Finding clothes', 0.3);
      ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
      return CutoutResult(
        'worn',
        true,
        [
          CutoutGarment('upper', _png(35, 48, 79), _png(35, 48, 79), 40, 48, [c('Navy', '#23304f')], ['released 2.0% skin/hair leak', 'reconstructed 11.0% hidden behind a hand/arm']),
          CutoutGarment('lower', _png(76, 106, 146), _png(76, 106, 146), 40, 48, [c('Denim', '#4c6a92')], ['partly outside the photo']),
        ],
        [],
        _png(1, 2, 3),
        {},
      );
    };
    final s = await _app(t);
    importQueue.clear();
    final before = s.items.length;
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => ImportPhotos(initial: [Uint8List(8)])));
    await settle(t);
    expect(find.text('Found 2 pieces'), findsOneWidget);
    // a piece a hand covered a lot of: a tip for a better photo
    expect(find.textContaining('A hand or arm covered part of it'), findsOneWidget);
    expect(find.textContaining('Part of it is outside the photo'), findsOneWidget);
    if (const bool.fromEnvironment('STOP')) return;
    // the cut-off bottoms start unticked, so only one is added
    expect(find.text('Add 1 item to closet'), findsOneWidget);
    await t.tap(find.text('Add 1 item to closet'));
    await settle(t);
    expect(s.items.length, before + 1);
    // the very first real cutouts get the "closet is ready" moment
    expect(find.text('Your closet is ready'), findsOneWidget);
    await t.tap(find.text('See my outfits'));
    await settle(t);
    expect(shellTab.value, 1);
    final added = s.itemsNewestFirst.first;
    expect(added.name, 'Navy top');
    expect(added.image, isNotNull);
    expect(await t.runAsync(() => s.blob(added.image!)), isNotNull);
    await t.runAsync(s.flush);
  });

  testWidgets('shop: back from the store → "Did you buy it?" → arriving item', (t) async {
    final s = await _app(t);
    final p = s.catalog!.products.first;
    s.pendingPurchase = PendingPurchase(p.id, p.offers.first.store, p.offers.first.price, 0);
    showBought(navigatorKey.currentContext!);
    await settle(t);
    expect(find.textContaining('Did you buy the'), findsOneWidget);
    await t.tap(find.text('Yes, add to my closet'));
    await settle(t);
    expect(find.text('Added to your closet'), findsOneWidget);
    final it = s.items.firstWhere((i) => i.productId == p.id);
    expect(it.arriving, isTrue);
    expect(s.pendingPurchase, isNull);
    navigatorKey.currentState!.pop(); // close the sheet
    await settle(t);
    await t.runAsync(s.flush);
  });

  testWidgets('item: delete, then undo', (t) async {
    final s = await _app(t);
    final it = s.itemsNewestFirst.first;
    navigatorKey.currentState!.pushNamed('/item/${it.id}');
    await settle(t);
    await t.tap(find.bySemanticsLabel('More options'));
    await settle(t);
    await t.tap(find.text('Delete'));
    await settle(t);
    expect(s.item(it.id), isNull);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.item(it.id), isNotNull);
    await t.pump(const Duration(seconds: 9)); // the deferred image clean-up timer
    await t.runAsync(s.flush);
  });

  testWidgets('item: a price typed with separators and paise is read right', (t) async {
    final s = await _app(t);
    final it = s.itemsNewestFirst.first;
    navigatorKey.currentState!.pushNamed('/item/${it.id}/edit');
    await settle(t);
    final field = find.byWidgetPredicate((w) => w is TextField && w.keyboardType == TextInputType.number);
    await t.ensureVisible(field);
    await t.enterText(field, '₹1,299.50');
    final save = find.text('Save', skipOffstage: false);
    await t.ensureVisible(save);
    await settle(t);
    await t.tap(save);
    await settle(t);
    expect(s.item(it.id)!.price, 1300);
    await t.runAsync(s.flush);
  });

  testWidgets('trip: plan four days into the planner', (t) async {
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/trip');
    await settle(t);
    await t.tap(find.text('Add 4 days to my planner'));
    await settle(t);
    expect(s.plans.length, 4);
    expect(shellTab.value, 1);
    expect(outfitsView.value, 1);
    await t.runAsync(s.flush);
  });

  testWidgets('closet: long-press to select, bulk "in the wash", undo, bulk delete', (t) async {
    final s = await _app(t);
    final a = s.itemsNewestFirst[0], b = s.itemsNewestFirst[1];
    await t.ensureVisible(find.text(a.name));
    await settle(t);
    await t.longPress(find.text(a.name));
    await settle(t);
    await t.ensureVisible(find.text(b.name));
    await settle(t);
    await t.tap(find.text(b.name));
    await settle(t);
    expect(find.text('2 selected'), findsOneWidget);
    await t.tap(find.text('In the wash'));
    await settle(t);
    expect(s.item(a.id)!.inWash && s.item(b.id)!.inWash, isTrue);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.item(a.id)!.inWash || s.item(b.id)!.inWash, isFalse);
    await t.ensureVisible(find.text(a.name));
    await settle(t);
    await t.longPress(find.text(a.name));
    await settle(t);
    await t.tap(find.text('Delete'));
    await settle(t);
    expect(s.item(a.id), isNull);
    await t.pump(const Duration(seconds: 9));
    await t.runAsync(s.flush);
  });

  testWidgets('saved outfits: long-press to rename and move', (t) async {
    final s = await _app(t);
    final ids =
        s.pieces.where((p) => p.category == Category.top).take(1).map((p) => p.key).toList() +
        s.pieces.where((p) => p.category == Category.bottom).take(1).map((p) => p.key).toList();
    s.saveOutfit(Outfit(id: 'o1', name: 'Old name', itemIds: ids, createdAt: 1, collection: 'Office'));
    shellTab.value = 1;
    outfitsView.value = 2;
    await settle(t);
    await t.longPress(find.byType(Collage).first);
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'Monday meeting');
    await t.tap(find.text('Weekend').last);
    await t.tap(find.text('Save changes'));
    await settle(t);
    final o = s.outfits.firstWhere((x) => x.id == 'o1');
    expect(o.name, 'Monday meeting');
    expect(o.collection, 'Weekend');
    await t.runAsync(s.flush);
  });

  testWidgets('import keeps going after leaving the screen; the closet shows it', (t) async {
    cutoutProcessor = (bytes, {onProgress}) async {
      final c = ColourInfo(hex: '#23304f', name: 'Navy', share: 1, lab: hexToLab('#23304f'), neutral: true);
      return CutoutResult(
        'worn',
        true,
        [
          CutoutGarment('upper', _png(35, 48, 79), _png(35, 48, 79), 40, 48, [c], []),
        ],
        [],
        _png(1, 2, 3),
        {},
      );
    };
    final s = await _app(t);
    importQueue.clear();
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => ImportPhotos(initial: [Uint8List(8)])));
    await t.pump();
    navigatorKey.currentState!.pop(); // leave straight away
    await settle(t);
    expect(find.text('1 piece ready to review'), findsOneWidget);
    await t.tap(find.text('1 piece ready to review'));
    await settle(t);
    expect(find.text('Found 1 piece'), findsOneWidget);
    importQueue.clear();
    await t.runAsync(s.flush);
  });

  testWidgets('planner: plan my week, then undo', (t) async {
    final s = await _app(t);
    shellTab.value = 1;
    outfitsView.value = 1;
    await settle(t);
    await t.tap(find.text('Plan my week'));
    await settle(t);
    expect(s.plans.length, greaterThanOrEqualTo(5));
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.plans, isEmpty);
    await t.runAsync(s.flush);
  });

  testWidgets('shop: "did you buy it?" also comes up after the app was closed', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      await seedSample(s);
    });
    s.setSetting('onboarded', true);
    final p = s.catalog!.products.first;
    s.pendingPurchase = PendingPurchase(p.id, p.offers.first.store, p.offers.first.price, DateTime.now().millisecondsSinceEpoch - 60000);
    // a "fresh start": the app is created with a store that finishes loading afterwards
    final fresh = AppStore(storage: s.storage);
    await t.pumpWidget(FittedApp(store: fresh));
    await t.runAsync(() async {
      await s.flush();
      await fresh.load();
    });
    await settle(t);
    expect(find.textContaining('Did you buy the'), findsOneWidget);
    await t.tap(find.text('Not yet'));
    await settle(t);
    expect(fresh.pendingPurchase, isNull);
    await t.runAsync(fresh.flush);
  });

  testWidgets('item: plan it for a day with an outfit built around it', (t) async {
    final s = await _app(t);
    final jeans = s.items.firstWhere((i) => i.name.contains('jeans'));
    navigatorKey.currentState!.pushNamed('/item/${jeans.id}');
    await settle(t);
    await t.tap(find.text('Plan'));
    await settle(t);
    await t.tap(find.byType(Collage).last);
    await settle(t);
    final tomorrow = addDays(todayISO(), 1);
    expect(s.plans[tomorrow]?.itemIds, contains(jeans.id));
    await t.runAsync(s.flush);
  });

  testWidgets('today: the same outfit stays on screen after "Wear this"', (t) async {
    final s = await _app(t);
    shellTab.value = 1;
    outfitsView.value = 0;
    await settle(t);
    String shown() => t.getSemantics(find.byType(Collage).hitTestable().first).label;
    final before = shown();
    await t.scrollUntilVisible(find.text('Wear this'), 200, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(find.text('Wear this'));
    await t.pumpAndSettle();
    await t.tap(find.text('Wear this'));
    await settle(t);
    await t.ensureVisible(find.byType(Collage).first);
    await t.pumpAndSettle();
    expect(shown(), before);
    expect(s.wearOn(todayISO()), isNotNull);
    await t.runAsync(s.flush);
  });

  testWidgets('shop: a dismissed "did you buy it?" is not asked again, and never twice at once', (t) async {
    final s = await _app(t);
    final p = s.catalog!.products.first;
    s.pendingPurchase = PendingPurchase(p.id, p.offers.first.store, p.offers.first.price, 0);
    showBought(navigatorKey.currentContext!);
    showBought(navigatorKey.currentContext!); // e.g. a second resume while the sheet is open
    await settle(t);
    expect(find.textContaining('Did you buy the'), findsOneWidget);
    navigatorKey.currentState!.pop(); // swipe the sheet away
    await settle(t);
    expect(s.pendingPurchase, isNull);
    await t.runAsync(s.flush);
  });

  testWidgets('closet: remove the sample clothes', (t) async {
    final s = await _app(t);
    final n = s.items.length;
    expect(find.text('These are sample clothes'), findsOneWidget);
    await t.tap(find.text('Remove'));
    await settle(t);
    expect(s.items, isEmpty);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.items.length, n);
    await t.runAsync(s.flush);
  });

  testWidgets('appearance: dark theme switches in place and every tab renders', (t) async {
    final s = await _app(t);
    addTearDown(() => T.dark = false);
    s.setSetting('appearance', 'dark');
    await settle(t);
    expect(T.dark, isTrue);
    expect(t.widgetList<Scaffold>(find.byType(Scaffold)).map((x) => x.backgroundColor).whereType<Color>().any((c) => c.computeLuminance() < 0.05), isTrue);
    for (var k = 0; k < 4; k++) {
      shellTab.value = k;
      await settle(t);
      expect(t.takeException(), isNull);
    }
    s.setSetting('appearance', 'light');
    await settle(t);
    expect(T.dark, isFalse);
  });

  testWidgets('builder: picking a top moves on to bottoms, then saves', (t) async {
    final s = await _app(t);
    final before = s.outfits.length;
    navigatorKey.currentState!.pushNamed('/builder');
    await settle(t);
    await t.tap(find.bySemanticsLabel(RegExp('^Navy piqué polo')).first);
    await settle(t);
    // the bottoms are on show without tapping "Bottom"
    final jeans = find.bySemanticsLabel(RegExp('^Denim straight jeans')).first;
    await t.ensureVisible(jeans);
    await t.tap(jeans);
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^No shoes')), findsOneWidget); // and now the shoes
    await t.tap(find.text('Save'));
    await settle(t);
    expect(s.outfits.length, before + 1);
    expect(s.outfits.last.itemIds.length, 2);
    await t.runAsync(s.flush);
  });

  testWidgets('import: a photo with no clothes says so', (t) async {
    cutoutProcessor = (bytes, {onProgress}) async => CutoutResult('worn', true, [], [], _png(1, 2, 3), {});
    final s = await _app(t);
    importQueue.clear();
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => ImportPhotos(initial: [Uint8List(8)])));
    await settle(t);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('no clothes found')), findsOneWidget);
    expect(find.textContaining('No clothes found in 1 photo'), findsOneWidget);
    importQueue.clear();
    await t.runAsync(s.flush);
  });

  testWidgets('search: colour families and everyday names', (t) async {
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/search');
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'blue');
    await settle(t);
    expect(find.text('Navy piqué polo'), findsOneWidget);
    expect(find.text('Denim straight jeans'), findsOneWidget);
    expect(find.text('Black crew-neck tee'), findsNothing);
    await t.enterText(find.byType(TextField).first, 'pants');
    await settle(t);
    expect(find.text('Beige slim chinos'), findsOneWidget);
    expect(find.text('Denim straight jeans'), findsOneWidget);
    expect(find.text('Navy piqué polo'), findsNothing);
    await t.runAsync(s.flush);
  });

  testWidgets('today: undo after "Wear this" keeps a piece logged on its own', (t) async {
    final s = await _app(t);
    final today = todayISO();
    s.wears.removeWhere((w) => w.date == today);
    final ps = s.resolve([s.items[0].id, s.items[3].id]);
    s.logWear([ps.first.key]); // worn on its own earlier
    logOutfit(navigatorKey.currentContext!, s, ps);
    await settle(t);
    expect(s.wearOn(today)!.itemIds.toSet(), ps.map((p) => p.key).toSet());
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.wearOn(today)?.itemIds, [ps.first.key]);
    await t.runAsync(s.flush);
  });

  testWidgets('search: plurals of category names', (t) async {
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/search');
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'dresses');
    await settle(t);
    expect(find.text('Navy shirt dress'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'accessories');
    await settle(t);
    expect(find.text('Tan leather tote'), findsOneWidget);
    await t.runAsync(s.flush);
  });

  testWidgets('today: "Plan tomorrow" opens the picker for tomorrow', (t) async {
    final s = await _app(t);
    shellTab.value = 1;
    outfitsView.value = 0;
    s.plans.remove(addDays(todayISO(), 1));
    await settle(t);
    await t.tap(find.text('Wear this'));
    await settle(t);
    await t.tap(find.textContaining('Plan tomorrow'));
    await settle(t);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.textContaining('Tomorrow ·'), findsWidgets);
    await t.runAsync(s.flush);
  });

  testWidgets('planner: plans beyond this week show under Later', (t) async {
    final s = await _app(t);
    final d = addDays(todayISO(), 20);
    s.setPlan(Plan(d, [s.items.firstWhere((i) => i.category == Category.dress).id], 'Travel'));
    shellTab.value = 1;
    outfitsView.value = 1;
    await settle(t);
    for (var k = 0; k < 8 && find.text('Later').evaluate().isEmpty; k++) {
      await t.drag(find.text('Plan my week'), const Offset(0, -500), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 300));
      if (find.text('Plan my week').evaluate().isEmpty) {
        await t.dragFrom(const Offset(195, 600), const Offset(0, -500));
        await t.pump(const Duration(milliseconds: 300));
      }
    }
    expect(find.text('Later'), findsOneWidget);
    await t.runAsync(s.flush);
  });

  testWidgets('profile: tap a logged day to see it, then take it off the log and undo', (t) async {
    final s = await _app(t);
    final y = addDays(todayISO(), -1);
    final before = List<String>.of(s.wearOn(y)!.itemIds);
    shellTab.value = 3;
    await settle(t);
    await t.tap(find.bySemanticsLabel(RegExp('What you wore on Yesterday')));
    await settle(t);
    expect(find.text('Yesterday'), findsOneWidget);
    await t.tap(find.text('Remove'));
    await settle(t);
    expect(s.wearOn(y), isNull);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.wearOn(y)!.itemIds.toSet(), before.toSet());
    await t.runAsync(s.flush);
  });

  testWidgets('item: "add price" opens the editor at the price', (t) async {
    final s = await _app(t);
    final it = s.itemsNewestFirst.first..price = null;
    s.putItems([it]);
    navigatorKey.currentState!.pushNamed('/item/${it.id}');
    await settle(t);
    final add = find.text('add price', skipOffstage: false);
    await t.ensureVisible(add);
    await t.tap(add);
    await settle(t);
    final field = t.widget<TextField>(find.byWidgetPredicate((w) => w is TextField && w.keyboardType == TextInputType.number));
    expect(field.autofocus, isTrue);
    await t.runAsync(s.flush);
  });

  testWidgets('closet: "All clean" brings every washed piece back, undo puts them back in the wash', (t) async {
    final s = await _app(t);
    final a = s.items[0].id, b = s.items[1].id;
    s.setInWash(a, true);
    s.setInWash(b, true);
    shellTab.value = 0;
    await settle(t);
    expect(find.textContaining('2 pieces in the wash'), findsOneWidget);
    await t.tap(find.text('All clean'));
    await settle(t);
    expect(s.items.where((i) => i.inWash), isEmpty);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.item(a)!.inWash && s.item(b)!.inWash, isTrue);
    await t.runAsync(s.flush);
  });

  testWidgets('planner: a picker asked for from another page opens once that page closes', (t) async {
    final s = await _app(t);
    shellTab.value = 1;
    outfitsView.value = 1; // the planner is already mounted
    s.plans.remove(addDays(todayISO(), 1));
    await settle(t);
    navigatorKey.currentState!.pushNamed('/notifications');
    await settle(t);
    // what the weather notification does
    planDayRequest.value = addDays(todayISO(), 1);
    openTab(navigatorKey.currentContext!, 1, view: 1);
    await settle(t);
    expect(find.byType(BottomSheet), findsOneWidget);
    await t.runAsync(s.flush);
  });

  testWidgets('profile: undo after removing a logged day brings back pieces since deleted', (t) async {
    final s = await _app(t);
    final y = addDays(todayISO(), -1);
    final before = List<String>.of(s.wearOn(y)!.itemIds);
    final gone = s.deleteItem(before.first)!;
    s.purgeImages([gone]);
    shellTab.value = 3;
    await settle(t);
    final day = find.bySemanticsLabel(RegExp('What you wore on Yesterday'));
    await t.ensureVisible(day);
    await t.tap(day);
    await settle(t);
    await t.tap(find.text('Remove'));
    await settle(t);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.wearOn(y)!.itemIds.toSet(), before.toSet());
    await t.runAsync(s.flush);
  });

  testWidgets('settings: hidden outfits can be shown again, taste can be reset (with undo)', (t) async {
    final s = await _app(t);
    s.hideOutfit([s.items[0].id, s.items[3].id], true);
    s.setSetting('votes', {'neutral': 2});
    navigatorKey.currentState!.pushNamed('/settings');
    await settle(t);
    final show = find.text('Show again', skipOffstage: false);
    await t.ensureVisible(show);
    await t.tap(show);
    await settle(t);
    expect(s.hiddenOutfits, isEmpty);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.hiddenOutfits.length, 1);
    final reset = find.text('Reset', skipOffstage: false);
    await t.ensureVisible(reset);
    await t.tap(reset);
    await settle(t);
    expect(s.setting<Map<String, int>>('votes', {}), isEmpty);
    await t.runAsync(s.flush);
  });

  testWidgets('closet: each tile is one screen-reader stop with tap and long-press', (t) async {
    final s = await _app(t);
    final handle = t.ensureSemantics();
    final tile = find.bySemanticsLabel(RegExp('^Navy piqué polo'));
    expect(tile, findsOneWidget);
    final node = t.getSemantics(tile);
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    expect(data.label, contains('Worn'));
    handle.dispose();
    await t.runAsync(s.flush);
  });

  testWidgets('closet: sort by cost per wear shows the priciest-per-wear piece first', (t) async {
    final s = await _app(t);
    shellTab.value = 0;
    await settle(t);
    await t.tap(find.byTooltip('Sort'));
    await settle(t);
    await t.tap(find.text('Cost per wear').last);
    await settle(t);
    final counts = s.wearCounts;
    double cpw(Item i) => i.price == null ? -1 : i.price! / ((counts[i.id] ?? 0) < 1 ? 1 : counts[i.id]!);
    final top = ([...s.items]..sort((a, b) => cpw(b).compareTo(cpw(a)))).first;
    expect(find.bySemanticsLabel(RegExp('^${RegExp.escape(top.name)}, ')), findsOneWidget);
    await t.runAsync(s.flush);
  });

  testWidgets('today: "how was yesterday?" — Not again hides that outfit from Today; Undo; samples never asked', (t) async {
    final s = await _app(t);
    shellTab.value = 1;
    outfitsView.value = 0;
    await settle(t);
    expect(find.text('How was yesterday’s outfit?'), findsNothing); // the sample closet's made-up history
    // a real outfit worn yesterday: the sample polo and chinos made into your own clothes
    final y = addDays(todayISO(), -1);
    for (final it in s.items) {
      it.notes = [];
    }
    s.wears.removeWhere((w) => w.date == y);
    final top = s.items.firstWhere((i) => i.name == 'Navy piqué polo'), bottom = s.items.firstWhere((i) => i.name == 'Beige slim chinos');
    s.logWear([top.id, bottom.id], y);
    await settle(t);
    expect(find.text('How was yesterday’s outfit?'), findsOneWidget);
    await t.tap(find.text('Not again'));
    await settle(t);
    final ctx = s.outfitContext;
    final shown = generate(s.available, ctx).where((o) => !isHiddenOutfit(s.hiddenOutfits, o.pieces)).toList();
    expect(shown.any((o) => o.pieces.any((p) => p.key == top.id) && o.pieces.any((p) => p.key == bottom.id)), isFalse);
    expect(find.text('How was yesterday’s outfit?'), findsNothing);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(s.hiddenOutfits, isEmpty);
    expect(find.text('How was yesterday’s outfit?'), findsOneWidget);
    await t.runAsync(s.flush);
  });

  testWidgets('import: a strapless top laid flat looks folded; marked strapless, it is kept as one that can be tried on', (t) async {
    cutoutProcessor = (bytes, {onProgress}) async {
      ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
      return CutoutResult(
        'product',
        false,
        [
          CutoutGarment('upper', _png(240, 200, 40), _png(240, 200, 40), 40, 48, [c('Yellow', '#f0c828')], [], straightIssues: const {'folded': 'it looks folded'}),
        ],
        [],
        _png(1, 2, 3),
        {},
      );
    };
    final s = await _app(t);
    importQueue.clear();
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => ImportPhotos(initial: [Uint8List(8)])));
    await settle(t);
    expect(find.text('Not straight: no try-on'), findsOneWidget);
    await t.tap(find.text('It is strapless'));
    await settle(t);
    expect(find.text('Not straight: no try-on'), findsNothing);
    expect(find.text('Not strapless'), findsOneWidget);
    await t.tap(find.text('Add 1 item to closet'));
    await settle(t);
    final it = s.itemsNewestFirst.first;
    expect(it.style, 'tube top');
    expect(it.notStraight, isNull);
    await t.runAsync(s.flush);
  });

  testWidgets('item: a top refused as folded can be marked strapless from its page', (t) async {
    final s = await _app(t);
    final img = await t.runAsync(() => s.putBlob(_png(240, 200, 40), 'png'));
    s.putItems([Item(id: 'bandeau', createdAt: 9, name: 'Yellow top', category: Category.top, colours: [], image: img, straightIssues: const {'folded': 'it looks folded'})]);
    navigatorKey.currentState!.pushNamed('/item/bandeau');
    await settle(t);
    expect(find.text("Can't be tried on yet"), findsOneWidget);
    final mark = find.text('It is a strapless top');
    await t.ensureVisible(mark);
    await t.tap(mark);
    await settle(t);
    expect(s.item('bandeau')!.style, 'tube top');
    expect(s.item('bandeau')!.notStraight, isNull);
    expect(find.text("Can't be tried on yet"), findsNothing);
    await t.runAsync(s.flush);
  });

  testWidgets('adding clothes shows which photos can be tried on', (t) async {
    await _app(t);
    importQueue.clear();
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const ImportPhotos()));
    await settle(t);
    expect(find.text('Only straight photos can be tried on'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^A top laid out straight')), findsOneWidget);
  });
}
