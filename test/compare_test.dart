// "Which one?": two outfits on you, side by side.
import 'dart:typed_data';

import 'package:fitted/engine/colors.dart';
import 'package:fitted/main.dart';
import 'package:fitted/models.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/onboarding.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

Uint8List _png(int w, int h, int r, int g, int b) => im.encodePng(im.Image(width: w, height: h, numChannels: 4)..clear(im.ColorRgba8(r, g, b, 255)));
Uint8List _jpg(int w, int h) => im.encodeJpg(im.Image(width: w, height: h)..clear(im.ColorRgb8(200, 200, 200)));
const _joints = <double>[185, 150, 115, 150, 198, 220, 102, 220, 205, 285, 95, 285, 172, 290, 128, 290, 175, 400, 125, 400, 176, 505, 124, 505];

Future<void> _until(WidgetTester t, Finder f) async {
  for (var i = 0; i < 80 && f.evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  testWidgets('a look shows the closest pieces you own, and your version can be tried on', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(s.load);
    s.setSetting('onboarded', true);
    ColourInfo c(String hex) => ColourInfo(hex: hex, name: 'Navy', share: 1, lab: hexToLab(hex), neutral: false);
    final img = await t.runAsync(() => s.putBlob(_png(40, 48, 30, 40, 80), 'png'));
    s.putItems([Item(id: 'mine', createdAt: 1, name: 'My navy polo', category: Category.top, style: 'polo', colours: [c('#26314f')], image: img)]);
    s.putLook(
      SavedLook(
        id: 'l1',
        createdAt: 1,
        name: 'Weekend look',
        pieces: [
          LookPiece(image: img!, w: 40, h: 48, category: Category.top, name: 'Navy polo', style: 'polo', colours: [c('#23304f')]),
          // something the closet does not have: the shop's closest product is offered
          LookPiece(image: img, w: 40, h: 48, category: Category.bottom, name: 'Beige chinos', style: 'chinos', colours: [c('#ddd3c0')]),
        ],
      ),
    );
    s.catalog = Catalog('INR', '', {}, [
      Product(id: 'p9', title: 'Stone chinos', style: 'chinos', category: Category.bottom, colourName: 'Stone', colourHex: '#d9cfbb', warmth: 1, occasions: [], offers: [Offer('Shop', 1499, 'https://example.com/p9', '')]),
    ]);
    await t.pumpWidget(FittedApp(store: s));
    await settle(t);
    navigatorKey.currentState!.pushNamed('/looks/l1');
    await settle(t);
    await t.drag(find.byType(ListView).last, const Offset(0, -900));
    await settle(t);
    expect(find.text('Recreate it with your closet'), findsOneWidget);
    expect(find.text('My navy polo'), findsOneWidget);
    expect(find.text('You have this'), findsOneWidget);
    expect(find.text('Nothing like it yet'), findsOneWidget);
    expect(find.textContaining('Shop similar'), findsOneWidget);
    await t.tap(find.text('Try your version on'));
    await settle(t);
    expect(find.text('See it on you'), findsOneWidget); // the try-on, asking for the photo first
    await t.runAsync(s.flush);
  });

  testWidgets('saved outfits can be shown on you', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(s.load);
    s.setSetting('onboarded', true);
    final img = await t.runAsync(() => s.putBlob(_png(80, 90, 30, 40, 80), 'png'));
    s.putItems([Item(id: 'polo', createdAt: 2, name: 'Navy polo', category: Category.top, colours: [], image: img)]);
    s.saveOutfit(Outfit(id: 'o1', name: 'Friday', itemIds: ['polo'], createdAt: 1));
    final photo = await t.runAsync(() => s.putBlob(_jpg(300, 600), 'jpg'));
    await t.runAsync(() => s.setTryOnBody(TryOnBody(photo!, 300, 600, _joints)));
    shellTab.value = 1;
    outfitsView.value = 2;
    await t.pumpWidget(FittedApp(store: s));
    await settle(t);
    await t.tap(find.text('On you'));
    await _until(t, find.bySemanticsLabel('Friday on you'));
    expect(find.bySemanticsLabel('Friday on you'), findsOneWidget);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    await t.runAsync(s.flush);
  });

  testWidgets('two outfits side by side on the try-on photo; first asks for the photo', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      await seedSample(s);
    });
    s.setSetting('onboarded', true);
    final tee = Item(id: 'tee', createdAt: 1, name: 'White tee', category: Category.top, colours: [], image: await t.runAsync(() => s.putBlob(_png(80, 90, 250, 250, 250), 'png')));
    final polo = Item(id: 'polo', createdAt: 2, name: 'Navy polo', category: Category.top, colours: [], image: await t.runAsync(() => s.putBlob(_png(80, 90, 30, 40, 80), 'png')));
    s.putItems([tee, polo]);
    await t.pumpWidget(FittedApp(store: s));
    await settle(t);
    navigatorKey.currentState!.pushNamed('/compare?a=tee&b=polo');
    await settle(t);
    expect(find.text('Take your try-on photo first'), findsOneWidget);
    final photo = await t.runAsync(() => s.putBlob(_jpg(300, 600), 'jpg'));
    await t.runAsync(() => s.setTryOnBody(TryOnBody(photo!, 300, 600, _joints)));
    await _until(t, find.bySemanticsLabel('Outfit B on you: Navy polo'));
    expect(find.bySemanticsLabel('Outfit A on you: White tee'), findsOneWidget);
    expect(find.bySemanticsLabel('Outfit B on you: Navy polo'), findsOneWidget);
    expect(find.text('Share A or B'), findsOneWidget);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    await t.runAsync(s.flush);
  });
}
