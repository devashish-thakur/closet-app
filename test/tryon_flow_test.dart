// Looks from links and the try-on, end to end, with fake networks (the real ones need the phone).
import 'dart:async';
import 'dart:typed_data';

import 'package:fitted/engine/colors.dart';
import 'package:fitted/engine/engine.dart';
import 'package:fitted/logic/linkimport.dart';
import 'package:fitted/main.dart';
import 'package:fitted/models.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/import.dart';
import 'package:fitted/screens/onboarding.dart';
import 'package:fitted/screens/tryon.dart';
import 'package:fitted/store/app_store.dart';
import 'package:fitted/tryon/compose.dart' show kindBag, kindJewel, kindShoes, kindWrist;
import 'package:fitted/tryon/scene.dart';
import 'package:fitted/ui/motion.dart' show Pressable;
import 'package:fitted/ui/widgets.dart' show FChip;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

Uint8List _png(int w, int h, int r, int g, int b) => im.encodePng(im.Image(width: w, height: h, numChannels: 4)..clear(im.ColorRgba8(r, g, b, 255)));

Uint8List _jpg(int w, int h) => im.encodeJpg(im.Image(width: w, height: h)..clear(im.ColorRgb8(200, 200, 200)));

/// A standing person in a 300x600 photo (x, y pairs: shoulders, elbows, wrists, hips, knees, ankles).
const _joints = <double>[185.0, 150, 115, 150, 198, 220, 102, 220, 205, 285, 95, 285, 172, 290, 128, 290, 175, 400, 125, 400, 176, 505, 124, 505];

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

/// Real image work (decoding) with a spinner on screen: wait for [f] without waiting for animations to end.
Future<void> _until(WidgetTester t, Finder f) async {
  for (var i = 0; i < 60 && f.evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 40));
  }
}

/// Someone standing straight in a worn photo, in the 40x48 top's own pixels (shoulders at its
/// top corners, hips at its hem; the rest below it).
const _wornTop = <double>[30, 4, 10, 4, 34, 20, 6, 20, 36, 34, 4, 34, 27, 44, 13, 44, 27, 70, 13, 70, 27, 95, 13, 95];

CutoutResult _twoPieces() {
  ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
  return CutoutResult(
    'worn',
    true,
    [
      CutoutGarment('upper', _png(40, 48, 35, 48, 79), _png(40, 48, 35, 48, 79), 40, 48, [c('Navy', '#23304f')], [], joints: _wornTop),
      CutoutGarment('lower', _png(40, 60, 76, 106, 146), _png(40, 60, 76, 106, 146), 40, 60, [c('Denim', '#4c6a92')], [], style: 'jeans'),
    ],
    [],
    _jpg(30, 40),
    {},
  );
}

void main() {
  final realGet = pageGet;
  final realCut = cutoutProcessor;
  final realMapper = clothesMapper;
  var mapped = 0;
  setUp(() {
    mapped = 0;
    // the person's own clothes: a top from the shoulders to the hips
    clothesMapper = (img) async {
      mapped++;
      final px = Uint8List(img.w * img.h * 4);
      for (var y = 0; y < img.h; y++) {
        for (var x = 0; x < img.w; x++) {
          final i = (y * img.w + x) * 4;
          if (y > img.h * 0.25 && y < img.h * 0.5 && x > img.w * 0.3 && x < img.w * 0.7) px[i] = 255;
          px[i + 2] = 255;
          px[i + 3] = 255;
        }
      }
      return px;
    };
  });
  tearDown(() {
    pageGet = realGet;
    cutoutProcessor = realCut;
    clothesMapper = realMapper;
  });

  testWidgets('a page picture that is not straight: the page\'s other pictures are offered, and a straight one is kept', (t) async {
    pageGet = (url, headers) async {
      // the posed picture and the flat one are told apart by their size
      if (url.path.endsWith('posed.jpg')) return http.Response.bytes(Uint8List(4000), 200, headers: {'content-type': 'image/jpeg'});
      if (url.path.endsWith('flat.jpg')) return http.Response.bytes(Uint8List(5000), 200, headers: {'content-type': 'image/jpeg'});
      return http.Response(
        '<meta property="og:title" content="Navy polo"><script type="application/ld+json">{"@type":"Product","name":"Navy polo","image":["https://cdn.shop.in/posed.jpg","https://cdn.shop.in/flat.jpg"]}</script>',
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      );
    };
    ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
    cutoutProcessor = (bytes, {onProgress}) async => CutoutResult(
      'product',
      false,
      [
        CutoutGarment('upper', teePng(40, 48, 35, 48, 79), teePng(40, 48, 35, 48, 79), 40, 48, [c('Navy', '#23304f')], [],
            straightIssues: bytes.length == 4000 ? const {'top': 'the person wearing it is turned to the side'} : const {}),
      ],
      [],
      _jpg(30, 40),
      {},
    );
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/looks');
    await settle(t);
    await t.enterText(find.byType(TextField), 'https://www.myntra.com/polo/9');
    await t.tap(find.text('Find the look'));
    await settle(t);
    expect(find.text('Which picture shows the look?'), findsOneWidget);
    await t.tap(find.byType(Pressable).first); // the posed one
    await settle(t);
    await settle(t);
    // not straight: said so, and the other picture is offered
    expect(find.textContaining("That picture is not straight"), findsOneWidget);
    expect(find.text('Another picture from the page'), findsOneWidget);
    expect(find.byType(Pressable), findsOneWidget);
    expect(s.looks.single.pieces.single.notStraight, isNotNull);
    await t.tap(find.byType(Pressable).first); // the flat one
    await settle(t);
    await settle(t);
    // the crooked look made way for the straight one
    expect(s.looks.single.pieces.single.notStraight, isNull);
    expect(find.text('In this look'), findsOneWidget);
    await t.runAsync(s.flush);
  });

  testWidgets('a shop link becomes a look: its pieces, into the closet, and it survives the look being deleted', (t) async {
    final asked = <String>[];
    pageGet = (url, headers) async {
      asked.add(url.toString());
      if (url.path.endsWith('.jpg')) return http.Response.bytes(Uint8List(4000), 200, headers: {'content-type': 'image/jpeg'});
      return http.Response(
        '<meta property="og:title" content="Navy polo with jeans"><meta property="og:image" content="https://cdn.shop.in/look.jpg">',
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      );
    };
    cutoutProcessor = (bytes, {onProgress}) async => _twoPieces();
    final s = await _app(t);
    final before = s.items.length;
    navigatorKey.currentState!.pushNamed('/looks');
    await settle(t);
    await t.enterText(find.byType(TextField), 'Look at this https://www.myntra.com/polo/123');
    await t.tap(find.text('Find the look'));
    await settle(t);
    await settle(t);
    expect(asked, ['https://www.myntra.com/polo/123', 'https://cdn.shop.in/look.jpg']);
    // the look's own page, with both pieces
    expect(find.text('Navy polo with jeans'), findsOneWidget);
    expect(find.text('Navy top'), findsOneWidget);
    expect(find.text('Denim jeans'), findsOneWidget);
    expect(find.text('Open on Myntra'), findsOneWidget);
    final look = s.looks.single;
    expect(look.link, 'https://www.myntra.com/polo/123');
    expect(look.pieces.first.joints, hasLength(24)); // the wearer's joints are kept for the try-on
    expect(s.items.length, before); // nothing joins the closet unasked
    // one piece into the closet
    await t.ensureVisible(find.text('Add to closet').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Add to closet').first);
    await settle(t);
    expect(s.items.length, before + 1);
    final item = s.items.last;
    expect(item.name, 'Navy top');
    expect(item.joints, hasLength(24));
    expect(find.text('In your closet'), findsOneWidget);
    // deleting the look keeps the closet item's picture and drops the rest
    final keptImage = item.image!, otherImage = look.pieces[1].image;
    await t.runAsync(() => s.deleteLook(look.id));
    expect(s.looks, isEmpty);
    expect(await t.runAsync(() => s.storage.readBlob(keptImage)), isNotNull);
    expect(await t.runAsync(() => s.storage.readBlob(otherImage)), isNull);
    await t.runAsync(s.flush);
  });

  testWidgets('a shop product with a picture: "Try it on" cuts it out and goes straight to the try-on', (t) async {
    pageGet = (url, headers) async => http.Response.bytes(Uint8List(5000), 200, headers: {'content-type': 'image/jpeg'});
    cutoutProcessor = (bytes, {onProgress}) async => _twoPieces();
    final s = await _app(t);
    // the sample feed has no pictures: give one product a picture
    final p = s.catalog!.products.firstWhere((p) => p.category == Category.top);
    final withPicture = Product(
      id: p.id,
      title: p.title,
      style: p.style,
      category: p.category,
      colourName: p.colourName,
      colourHex: p.colourHex,
      warmth: p.warmth,
      occasions: p.occasions,
      offers: p.offers,
      image: 'https://cdn.shop.in/${p.id}.jpg',
    );
    s.catalog!.products[s.catalog!.products.indexOf(p)] = withPicture;
    navigatorKey.currentState!.pushNamed('/product/${p.id}');
    await settle(t);
    await t.tap(find.text('Try it on'));
    await settle(t);
    await settle(t);
    expect(find.text('Try it on'), findsWidgets); // the try-on screen's title
    expect(find.text('See it on you'), findsOneWidget); // no photo of the person yet
    expect(find.bySemanticsLabel(RegExp('^The try-on pose')), findsOneWidget); // the one pose, drawn
    // the picture had a top and trousers: only the top (the product) is kept
    expect(s.looks.single.name, p.title);
    expect(s.looks.single.pieces.map((x) => x.category), [Category.top]);
    // put something from the closet on with it
    final jeans = Item(id: 'jeans1', createdAt: 2, name: 'Blue jeans', category: Category.bottom, colours: [], image: await t.runAsync(() => s.putBlob(_png(60, 120, 60, 90, 140), 'png')));
    s.putItems([jeans]);
    final photo = await t.runAsync(() => s.putBlob(_jpg(300, 600), 'jpg'));
    await t.runAsync(() => s.setTryOnBody(TryOnBody(photo!, 300, 600, _joints)));
    await _until(t, find.bySemanticsLabel(RegExp('You wearing')));
    // the product itself is drawn (cut from a photo of someone standing straight)
    expect(find.bySemanticsLabel(RegExp('You wearing ${RegExp.escape(s.looks.single.pieces.single.name)}')), findsOneWidget);
    // (below the picture)
    await t.drag(find.byType(ListView).last, const Offset(0, -600));
    await t.pump();
    await t.tap(find.text('Add from closet'));
    await _until(t, find.text('Wear it with'));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Blue jeans').last);
    await _until(t, find.widgetWithText(FChip, 'Blue jeans'));
    expect(find.widgetWithText(FChip, 'Blue jeans'), findsOneWidget);
    await t.drag(find.byType(ListView).last, const Offset(0, 600));
    await _until(t, find.bySemanticsLabel(RegExp('You wearing .*Blue jeans')));
    expect(find.bySemanticsLabel(RegExp('You wearing .*Blue jeans')), findsOneWidget);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    await t.runAsync(s.flush);
  });

  testWidgets('trying on shop shoes: the shoes are kept (as shoes, with their style), not what the model wears', (t) async {
    pageGet = (url, headers) async => http.Response.bytes(Uint8List(5000), 200, headers: {'content-type': 'image/jpeg'});
    ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
    cutoutProcessor = (bytes, {onProgress}) async => CutoutResult(
      'worn',
      true,
      [
        CutoutGarment('lower', _png(40, 60, 76, 106, 146), _png(40, 60, 76, 106, 146), 40, 60, [c('Denim', '#4c6a92')], []),
        CutoutGarment('item', _png(60, 24, 240, 240, 240), _png(60, 24, 240, 240, 240), 60, 24, [c('White', '#f0f0f0')], []),
      ],
      [],
      _jpg(30, 40),
      {},
    );
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/looks?try=1&cat=shoes&style=sneakers&link=${Uri.encodeQueryComponent('https://cdn.shop.in/s.jpg')}&name=White%20sneakers');
    await settle(t);
    await settle(t);
    final piece = s.looks.single.pieces.single;
    expect(piece.category, Category.shoes);
    expect(piece.style, 'sneakers');
    expect(tryOnLayer(piece.category, piece.style), kindShoes);
    await t.runAsync(s.flush);
  });

  testWidgets('a shop page that names its accessory: the accessory in the picture is kept as that kind', (t) async {
    pageGet = (url, headers) async => http.Response.bytes(Uint8List(5000), 200, headers: {'content-type': 'image/jpeg'});
    ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
    cutoutProcessor = (bytes, {onProgress}) async => CutoutResult(
      'worn',
      true,
      [
        CutoutGarment('upper', _png(40, 48, 35, 48, 79), _png(40, 48, 35, 48, 79), 40, 48, [c('Navy', '#23304f')], []),
        CutoutGarment('item', _png(30, 24, 220, 180, 60), _png(30, 24, 220, 180, 60), 30, 24, [c('Gold', '#dcb43c')], []),
      ],
      [],
      _jpg(30, 40),
      {},
    );
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/looks?link=${Uri.encodeQueryComponent('https://cdn.shop.in/j.jpg')}&name=${Uri.encodeQueryComponent('Women Gold-Toned Jhumkas | Nykaa Fashion')}');
    await settle(t);
    await settle(t);
    final pieces = s.looks.single.pieces;
    final jewel = pieces.singleWhere((p) => p.category == Category.accessory);
    expect(jewel.style, 'earrings');
    expect(jewel.name, 'Gold earrings');
    expect(tryOnLayer(jewel.category, jewel.style), kindJewel);
    expect(pieces.singleWhere((p) => p.category == Category.top).style, isNot('earrings'));
    await t.runAsync(s.flush);
  });

  testWidgets('an accessory from a plain picture: its kind is picked on the look, then it can be tried on', (t) async {
    pageGet = (url, headers) async => http.Response.bytes(Uint8List(5000), 200, headers: {'content-type': 'image/jpeg'});
    ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
    cutoutProcessor = (bytes, {onProgress}) async => CutoutResult(
      'product',
      false,
      [
        CutoutGarment('item', _png(30, 24, 220, 180, 60), _png(30, 24, 220, 180, 60), 30, 24, [c('Gold', '#dcb43c')], []),
      ],
      [],
      _jpg(30, 40),
      {},
    );
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/looks?link=${Uri.encodeQueryComponent('https://cdn.shop.in/x.jpg')}&name=Summer%20look');
    await settle(t);
    await settle(t);
    final piece = s.looks.single.pieces.single;
    expect(piece.style, isNull);
    expect(piece.name, 'Gold item');
    await _until(t, find.text('What is it?'));
    await t.ensureVisible(find.text('What is it?'));
    await t.tap(find.text('What is it?'));
    await settle(t);
    await t.tap(find.text('Jewellery'));
    await settle(t);
    expect(piece.style, 'jewellery');
    expect(piece.name, 'Gold jewellery');
    expect(find.text('Change kind'), findsOneWidget);
    expect(find.text('Accessory · jewellery'), findsOneWidget);
    expect(tryOnLayer(piece.category, piece.style), kindJewel);
    await t.runAsync(s.flush);
  });

  testWidgets('a strapless top from a plain picture looks folded: the person says it is strapless, then it can be tried on', (t) async {
    pageGet = (url, headers) async => http.Response.bytes(Uint8List(5000), 200, headers: {'content-type': 'image/jpeg'});
    ColourInfo c(String n, String hex) => ColourInfo(hex: hex, name: n, share: 1, lab: hexToLab(hex), neutral: true);
    const why = 'it looks folded, or its sleeves are tucked in or lie against its sides';
    cutoutProcessor = (bytes, {onProgress}) async => CutoutResult(
      'product',
      false,
      [
        CutoutGarment('upper', _png(60, 30, 240, 200, 40), _png(60, 30, 240, 200, 40), 60, 30, [c('Yellow', '#f0c828')], [], straightIssues: const {'folded': why}),
      ],
      [],
      _jpg(30, 40),
      {},
    );
    final s = await _app(t);
    navigatorKey.currentState!.pushNamed('/looks?link=${Uri.encodeQueryComponent('https://cdn.shop.in/y.jpg')}&name=Beach');
    await settle(t);
    await settle(t);
    final piece = s.looks.single.pieces.single;
    expect(piece.notStraight, contains('folded'));
    await _until(t, find.text('It is strapless'));
    expect(find.text('Not straight — not tried on'), findsOneWidget);
    await t.ensureVisible(find.text('It is strapless'));
    await t.drag(find.byType(Scrollable).first, const Offset(0, -300)); // (clear of the bar at the bottom)
    await t.pump();
    await t.tap(find.text('It is strapless'));
    await settle(t);
    expect(piece.style, 'tube top');
    expect(piece.notStraight, isNull);
    expect(find.text('Not straight — not tried on'), findsNothing);
    expect(find.text('Not strapless'), findsOneWidget); // (and back, if that was a mistake)
    await t.runAsync(s.flush);
  });

  test('an accessory whose kind is not known is not guessed (no bag in the hand)', () {
    expect(tryOnLayer(Category.accessory), -1);
    expect(tryOnLayer(Category.accessory, 'bag'), kindBag);
    expect(tryOnLayer(Category.accessory, 'jewellery'), kindJewel);
    expect(tryOnLayer(Category.accessory, 'necklace'), kindJewel);
    expect(tryOnLayer(Category.accessory, 'earrings'), kindJewel);
    expect(tryOnLayer(Category.accessory, 'watch'), kindWrist);
    expect(tryOnLayer(Category.accessory, 'bracelet'), kindWrist);
    expect(tryOnLayer(Category.accessory, 'anklet'), kindWrist);
  });

  testWidgets('a page that will not open says why, and a picture can be chosen instead', (t) async {
    pageGet = (url, headers) async => http.Response('no', 403);
    await _app(t);
    navigatorKey.currentState!.pushNamed('/looks?link=https%3A%2F%2Fwww.instagram.com%2Fp%2Fabc');
    await settle(t);
    await settle(t);
    expect(find.textContaining('Instagram did not let the app read that page'), findsOneWidget);
    expect(find.text('Choose a picture'), findsOneWidget);
  });

  testWidgets('try-on: first asks for a photo; with one, the outfit is drawn on it and pieces can be taken off', (t) async {
    final s = await _app(t);
    final top = Item(
      id: 'top1',
      createdAt: 1,
      name: 'Navy polo',
      category: Category.top,
      colours: [],
      image: await t.runAsync(() => s.putBlob(teePng(80, 90, 35, 48, 79), 'png')),
      imageW: 80,
      imageH: 90,
    );
    final jeans = Item(
      id: 'jeans1',
      createdAt: 2,
      name: 'Blue jeans',
      category: Category.bottom,
      colours: [],
      image: await t.runAsync(() => s.putBlob(_png(60, 120, 60, 90, 140), 'png')),
      imageW: 60,
      imageH: 120,
    );
    final shoes = Item(id: 'shoes1', createdAt: 3, name: 'White sneakers', category: Category.shoes, colours: [], image: await t.runAsync(() => s.putBlob(_png(40, 30, 240, 240, 240), 'png')));
    s.putItems([top, jeans, shoes]);
    navigatorKey.currentState!.pushNamed('/tryon?ids=top1,jeans1,shoes1');
    await settle(t);
    expect(find.text('See it on you'), findsOneWidget);
    expect(find.text('Take the photo'), findsOneWidget);
    // a photo arrives (taken or chosen)
    final photo = await t.runAsync(() => s.putBlob(_jpg(300, 600), 'jpg'));
    await t.runAsync(() => s.setTryOnBody(TryOnBody(photo!, 300, 600, _joints)));
    await _until(t, find.bySemanticsLabel('You wearing Navy polo, Blue jeans, White sneakers'));
    expect(find.text('See it on you'), findsNothing);
    expect(find.bySemanticsLabel('You wearing Navy polo, Blue jeans, White sneakers'), findsOneWidget);
    expect(find.text('Share picture'), findsOneWidget);
    // wear it today, straight from here
    await t.tap(find.bySemanticsLabel('Wear today'));
    await t.pump();
    expect(s.wearOn(todayISO())!.itemIds, containsAll(['top1', 'jeans1', 'shoes1']));
    await t.pump(const Duration(seconds: 5));
    expect(find.bySemanticsLabel('Worn today'), findsOneWidget);
    // under the picture: a chip per piece to take it off (the sneakers are at the feet now)
    await t.drag(find.byType(ListView), const Offset(0, -500));
    await t.pump();
    expect(find.textContaining('Not shown'), findsNothing);
    expect(find.widgetWithText(FChip, 'White sneakers'), findsOneWidget);
    await t.tap(find.text('Blue jeans'));
    await t.pump();
    await t.drag(find.byType(ListView), const Offset(0, 500));
    await _until(t, find.bySemanticsLabel('You wearing Navy polo, White sneakers'));
    expect(find.bySemanticsLabel('You wearing Navy polo, White sneakers'), findsOneWidget);
    // the clothes in the photo were worked out once, in the background, and kept with it
    await _until(t, find.text('never'));
    expect(mapped, 1);
    final kept = s.tryOnBody!;
    expect(kept.clothes, isNotNull);
    expect(await t.runAsync(() => s.blob(kept.clothes!)), isNotNull);
    // nudge the polo up a little: kept for the polo, and the picture is made again
    await t.drag(find.byType(ListView).last, const Offset(0, -500));
    await t.pump();
    await t.tap(find.text('Adjust fit'));
    await _until(t, find.text('Adjust the fit'));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.bySemanticsLabel('Raise Navy polo'));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Raise Navy polo'));
    await t.pump();
    expect(FitAdjust.of(s.settings, top.image!).up, 2);
    expect(find.text('+2'), findsOneWidget);
    await t.tap(find.text('Reset'));
    await t.pump();
    expect(FitAdjust.of(s.settings, top.image!).isNone, isTrue);
    await t.tap(find.bySemanticsLabel('Bigger Navy polo'));
    await t.pump();
    expect(FitAdjust.of(s.settings, top.image!).size, 1);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    await t.runAsync(s.flush);
  });

  testWidgets('a garment whose photo is not straight is not fitted: it is left out, with why', (t) async {
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      final body = TryOnBody(await s.putBlob(_jpg(300, 600), 'jpg'), 300, 600, _joints);
      // a top photographed folded: one sleeve only (not the same on both sides)
      final folded = im.Image(width: 100, height: 100, numChannels: 4);
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 100; x++) {
          if ((x >= 30 && x < 80) || (y < 30 && x < 30)) folded.setPixelRgba(x, y, 200, 30, 30, 255);
        }
      }
      final pieces = [
        TryPiece(name: 'Folded tee', image: await s.putBlob(im.encodePng(folded), 'png'), category: Category.top),
        TryPiece(name: 'Jeans', image: await s.putBlob(_png(60, 120, 60, 90, 140), 'png'), category: Category.bottom),
      ];
      final scene = await buildTryOn(body, pieces, s.blob);
      expect(scene.shown.map((p) => p.name), ['Jeans']);
      expect(scene.left.single.name, 'Folded tee');
      expect(scene.notStraight[pieces.first.image], contains('not photographed straight'));
      scene.dispose();
    });
  });

  testWidgets('the scene puts bottoms under tops under outer layers, and lands them on the body', (t) async {
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      final body = TryOnBody(await s.putBlob(_jpg(300, 600), 'jpg'), 300, 600, _joints);
      final pieces = [
        TryPiece(name: 'Jacket', image: await s.putBlob(teePng(90, 100, 10, 10, 10), 'png'), category: Category.outer),
        TryPiece(name: 'Tee', image: await s.putBlob(teePng(80, 90, 250, 250, 250), 'png'), category: Category.top),
        TryPiece(name: 'Jeans', image: await s.putBlob(_png(60, 120, 60, 90, 140), 'png'), category: Category.bottom),
        TryPiece(name: 'Bag', image: await s.putBlob(_png(30, 30, 1, 1, 1), 'png'), category: Category.accessory, style: 'bag'),
        TryPiece(name: 'Belt', image: await s.putBlob(_png(60, 8, 1, 1, 1), 'png'), category: Category.accessory, style: 'belt'),
        TryPiece(name: 'Hat', image: await s.putBlob(_png(40, 30, 1, 1, 1), 'png'), category: Category.accessory, style: 'hat'),
        TryPiece(name: 'Shoes', image: await s.putBlob(_png(80, 30, 200, 30, 30), 'png'), category: Category.shoes, style: 'sneakers'),
        TryPiece(name: 'Necklace', image: await s.putBlob(_png(40, 30, 30, 210, 30), 'png'), category: Category.accessory, style: 'necklace'),
        TryPiece(name: 'Earring', image: await s.putBlob(_png(10, 40, 1, 1, 1), 'png'), category: Category.accessory, style: 'jewellery'),
      ];
      final scene = await buildTryOn(body, pieces, s.blob);
      // shoes under trouser hems, then bottoms, tops, outer layers, the bag in front, jewellery last
      expect(scene.shown.map((p) => p.name), ['Shoes', 'Jeans', 'Tee', 'Belt', 'Jacket', 'Bag', 'Necklace']);
      // a hat and earrings need the head, which this body (an older photo) does not note
      expect(scene.left.map((p) => p.name), ['Hat', 'Earring']);
      // drawn: the chest shows the jacket (dark), the thigh shows the jeans (blue), beside the body is the photo (grey)
      final png = await scene.png();
      final img = im.decodePng(png)!;
      expect(img.width, 300);
      final chest = img.getPixel(150, 200), shin = img.getPixel(128, 380), wall = img.getPixel(20, 300);
      expect(chest.r, lessThan(40));
      expect(shin.b, greaterThan(shin.r + 40));
      expect((wall.r - 200).abs(), lessThan(12));
      // the shoes on the floor below the ankles (red), under nothing
      final foot = img.getPixel(124, 525);
      expect(foot.r, greaterThan(foot.g + 60));
      // the necklace (green) just below the neck, over the jacket
      final neck = img.getPixel(150, 152);
      expect(neck.g, greaterThan(neck.r + 60));
      scene.dispose();
    });
  });

  testWidgets('a garment whose picture cannot be read is listed as not shown; the rest still is', (t) async {
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      final body = TryOnBody(await s.putBlob(_jpg(300, 600), 'jpg'), 300, 600, _joints);
      final pieces = [
        TryPiece(name: 'Tee', image: await s.putBlob(teePng(80, 90, 250, 250, 250), 'png'), category: Category.top),
        TryPiece(name: 'Broken', image: await s.putBlob(Uint8List.fromList(List.filled(64, 7)), 'png'), category: Category.bottom),
      ];
      final scene = await buildTryOn(body, pieces, s.blob);
      expect(scene.shown.map((p) => p.name), ['Tee']);
      expect(scene.left.map((p) => p.name), ['Broken']);
      scene.dispose();
    });
  });

  testWidgets('two pictures built at once share one preparation of each garment', (t) async {
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      final body = TryOnBody(await s.putBlob(_jpg(300, 600), 'jpg'), 300, 600, _joints);
      final tee = TryPiece(name: 'Tee', image: await s.putBlob(teePng(80, 90, 250, 250, 250), 'png'), category: Category.top);
      var reads = 0;
      Future<Uint8List?> blob(String k) {
        if (k == tee.image) reads++;
        return s.blob(k);
      }

      final cache = PieceCache();
      final both = await Future.wait([
        buildTryOn(body, [tee], blob, cache: cache),
        buildTryOn(body, [tee], blob, cache: cache),
      ]);
      expect(reads, 1);
      for (final sc in both) {
        expect(sc.shown.single.name, 'Tee');
        sc.dispose();
      }
      cache.dispose();
      // closed: a later picture still works, preparing its own
      final late = await buildTryOn(body, [tee], blob, cache: cache);
      expect(late.shown.single.name, 'Tee');
      late.dispose();
    });
  });

  test('the clothes pass for an old photo never overwrites a newer photo; the newer one is done next', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final first = await s.putBlob(_jpg(30, 60), 'jpg');
    await s.setTryOnBody(TryOnBody(first, 30, 60, _joints));
    final release = Completer<void>();
    final seen = <int>[];
    clothesMapper = (img) async {
      seen.add(img.w);
      if (seen.length == 1) await release.future; // the first photo's pass is slow
      return Uint8List(img.w * img.h * 4);
    };
    final old = prepareBody(s);
    // meanwhile a new photo is kept
    final second = await s.putBlob(_jpg(20, 40), 'jpg');
    await s.setTryOnBody(TryOnBody(second, 20, 40, _joints));
    release.complete();
    await old;
    // wait for the follow-up pass on the new photo
    for (var i = 0; i < 50 && s.tryOnBody!.clothes == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(s.tryOnBody!.photo, second);
    expect(s.tryOnBody!.clothes, isNotNull);
    expect(seen, [30, 20]);
    expect(await s.blob(second), isNotNull);
  });

  test('fit adjustments of pieces that are gone are dropped at start', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final img = await s.putBlob(_png(10, 10, 1, 2, 3), 'png');
    s.putItems([Item(id: 'i', createdAt: 1, name: 'Top', category: Category.top, colours: [], image: img)]);
    s.setSetting('tryOnAdjust', {
      img: [1, 0, 0],
      'gone.png': [2, 0, 0],
    });
    await s.flush();
    final again = AppStore(storage: s.storage);
    await again.load();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((again.settings['tryOnAdjust'] as Map).keys, [img]);
  });

  test('looks and the try-on photo are kept through clean-up and come back from a backup', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final photo = await s.putBlob(_jpg(30, 40), 'jpg'), piece = await s.putBlob(_png(10, 10, 1, 2, 3), 'png'), bodyPhoto = await s.putBlob(_jpg(30, 60), 'jpg');
    final stray = await s.putBlob(_png(5, 5, 9, 9, 9), 'png');
    s.putLook(
      SavedLook(
        id: 'l1',
        createdAt: 1,
        name: 'Look',
        photo: photo,
        pieces: [LookPiece(image: piece, w: 10, h: 10, category: Category.top, name: 'Top', colours: [])],
      ),
    );
    await s.setTryOnBody(TryOnBody(bodyPhoto, 30, 60, _joints));
    await s.flush();
    // a fresh start: unused pictures go, the look's and the body photo stay
    final again = AppStore(storage: s.storage);
    await again.load();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await s.storage.readBlob(stray), isNull);
    for (final k in [photo, piece, bodyPhoto]) {
      expect(await s.storage.readBlob(k), isNotNull, reason: k);
    }
    expect(again.looks.single.pieces.single.name, 'Top');
    expect(again.tryOnBody!.joints, _joints);
    // a backup carries them to another phone
    final backup = await again.exportAll();
    final other = AppStore(storage: MemStorage());
    await other.load();
    await other.importAll(backup);
    expect(other.looks.single.id, 'l1');
    expect(await other.blob(piece), isNotNull);
    expect(await other.blob(bodyPhoto), isNotNull);
    // a new try-on photo replaces the old one's picture
    final newer = await other.putBlob(_jpg(20, 40), 'jpg');
    await other.setTryOnBody(TryOnBody(newer, 20, 40, _joints));
    expect(await other.storage.readBlob(bodyPhoto), isNull);
  });
}
