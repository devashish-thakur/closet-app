// Every screen at large accessibility text sizes (up to 200%), on small and large phones, light and dark,
// measured with the app's real fonts: no layout overflow.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:fitted/main.dart';
import 'package:fitted/models.dart';
import 'package:fitted/ui/theme.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/onboarding.dart';
import 'package:fitted/screens/tryon.dart' show BodyCaptureScreen;
import 'package:fitted/store/app_store.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart' show Scrollable, BottomSheet, MaterialPageRoute;
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

import 'logic_test.dart' show MemStorage;

/// The app's own fonts, so text is measured as on a phone (the default test font is much wider).
Future<void> loadAppFonts() async {
  for (final (family, files) in [
    ('Inter', ['Inter-400', 'Inter-500', 'Inter-600', 'Inter-700']),
    ('SpaceGrotesk', ['SpaceGrotesk-500', 'SpaceGrotesk-700']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync())));
    }
    await loader.load();
  }
}

Uint8List _png() => im.encodePng(im.Image(width: 40, height: 48, numChannels: 4)..clear(im.ColorRgba8(30, 40, 80, 255)));

void main() {
  setUpAll(loadAppFonts);
  for (final (name, size, scale, dark) in [
    ('small phone, 135% text', const Size(360, 690), 1.35, false),
    ('large phone, 100% text', const Size(430, 932), 1.0, false),
    ('small phone, 135% text, dark', const Size(360, 690), 1.35, true),
    ('tiny phone (320 wide), 135% text', const Size(320, 640), 1.35, false),
    ('phone at the largest text size (200%)', const Size(390, 844), 2.0, false),
    ('tablet, landscape', const Size(1024, 768), 1.0, false),
  ]) {
    testWidgets('all screens: $name', (t) async {
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(() {
        t.view.reset();
        t.platformDispatcher.clearTextScaleFactorTestValue();
        T.dark = false;
      });
      final store = AppStore(storage: MemStorage());
      await t.runAsync(() async {
        await store.load();
        await seedSample(store);
      });
      if (dark) store.setSetting('appearance', 'dark');
      // a plan beyond this week, so the planner's 'Later' list is drawn too
      store.setPlan(Plan(addDays(todayISO(), 15), [store.itemsNewestFirst.firstWhere((i) => i.category.name == 'dress').id], 'Travel'));
      await t.pumpWidget(FittedApp(store: store));
      await settle(t);
      expect(find.text('Your whole closet, from photos you already have'), findsOneWidget);
      store.setSetting('onboarded', true);
      await settle(t);
      for (var tab = 0; tab < 4; tab++) {
        shellTab.value = tab;
        await settle(t);
        if (tab == 1) {
          for (var v = 0; v < 3; v++) {
            outfitsView.value = v;
            await settle(t);
          }
        }
      }
      // a look from a picture (one piece), for the look and try-on screens
      final png = await t.runAsync(() => store.putBlob(_png(), 'png'));
      store.putLook(
        SavedLook(
          id: 'look1',
          createdAt: 1,
          name: 'Navy polo with chinos, from a very long product title that has to wrap',
          link: 'https://www.myntra.com/polo/123',
          pieces: [LookPiece(image: png!, w: 40, h: 48, category: Category.top, name: 'Navy polo', colours: [])],
        ),
      );
      final it = store.itemsNewestFirst.first;
      final p = store.catalog!.products.first;
      final ids = store.pieces.where((x) => x.category.name == 'top').first.key;
      final look = [ids, store.pieces.firstWhere((x) => x.category.name == 'bottom').key, 'p:${p.id}'].join(',');
      for (final r in [
        '/setup?next=back',
        '/search',
        '/import',
        '/item/${it.id}',
        '/item/${it.id}/edit',
        '/why?ids=$look',
        '/builder?with=${it.id}',
        '/builder',
        '/look?ids=$look',
        '/product/${p.id}',
        '/leaving/${p.id}/0?size=M',
        '/wishlist',
        '/notifications',
        '/settings',
        '/trip',
        '/looks',
        '/looks/look1',
        '/tryon?look=look1',
        '/compare?a=${it.id}&b=${it.id}',
      ]) {
        navigatorKey.currentState!.pushNamed(r);
        await settle(t);
        navigatorKey.currentState!.pop();
        await settle(t);
      }
      // the hands-free camera (no camera in tests: its fallback state)
      navigatorKey.currentState!.push(MaterialPageRoute<bool>(builder: (_) => const BodyCaptureScreen()));
      await settle(t);
      navigatorKey.currentState!.pop();
      await settle(t);
      // bottom sheets: tomorrow's outfit picker, and a day in "What you wore"
      shellTab.value = 1;
      outfitsView.value = 1;
      await settle(t);
      planDayRequest.value = addDays(todayISO(), 1);
      await settle(t);
      expect(find.byType(BottomSheet), findsOneWidget);
      navigatorKey.currentState!.pop();
      await settle(t);
      shellTab.value = 3;
      await settle(t);
      final day = find.bySemanticsLabel(RegExp('What you wore on'));
      if (day.evaluate().isNotEmpty) {
        Scrollable.ensureVisible(t.element(day.first), alignment: 0.4);
        await settle(t);
        await t.tap(day.first);
        await settle(t);
        expect(find.text('Why it worked'), findsOneWidget);
        navigatorKey.currentState!.pop();
        await settle(t);
      }
      await t.runAsync(store.flush);
    });
  }
}
