// The cutout brush editor: strokes in any direction erase (the page must not scroll instead),
// fast strokes leave no gaps, and one stroke is one undo step.
import 'dart:typed_data';

import 'package:fitted/main.dart';
import 'package:fitted/models.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/item.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';

import 'logic_test.dart' show MemStorage;
import 'helpers.dart';

Uint8List _png(int w, int h) => im.encodePng(im.Image(width: w, height: h, numChannels: 4)..clear(im.ColorRgba8(200, 30, 30, 255)));

Future<void> sp(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await t.pump(const Duration(milliseconds: 400));
  }
}

Future<(AppStore, Item)> _app(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844) * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final s = AppStore(storage: MemStorage());
  late Item it;
  await t.runAsync(() async {
    await s.load();
    final k = await s.putBlob(_png(200, 240), 'png');
    it = Item(id: 'x1', createdAt: 1, name: 'Red top', category: Category.top, colours: [], image: k, price: 100);
    s.putItems([it]);
  });
  s.setSetting('onboarded', true);
  await t.pumpWidget(FittedApp(store: s));
  await settle(t);
  navigatorKey.currentState!.pushNamed('/item/x1');
  await settle(t);
  navigatorKey.currentState!.pushNamed('/item/x1/edit');
  await sp(t);
  return (s, it);
}

int erased(CutoutEditorState st) {
  var n = 0;
  for (var i = 3; i < st.rgba!.length; i += 4) {
    if (st.rgba![i] == 0) n++;
  }
  return n;
}

void main() {
  testWidgets('a vertical stroke erases instead of scrolling the page', (t) async {
    await _app(t);
    final st = t.state<CutoutEditorState>(find.byType(CutoutEditor));
    final c = t.getCenter(find.byType(RawImage));
    final g = await t.startGesture(c - const Offset(0, 60));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, 10));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await sp(t);
    expect(erased(st), greaterThan(100));
    expect(st.undo.length, 1);
  });

  testWidgets('a fast horizontal swipe leaves no gaps', (t) async {
    await _app(t);
    final st = t.state<CutoutEditorState>(find.byType(CutoutEditor));
    final box = t.getRect(find.byType(RawImage));
    final g = await t.startGesture(Offset(box.left + 4, box.center.dy));
    for (var i = 0; i < 4; i++) {
      await g.moveBy(Offset((box.width - 8) / 4, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await sp(t);
    // the middle row of the cutout is erased all the way across (inside the stroke's span)
    final y = st.h ~/ 2;
    var gaps = 0;
    for (var x = st.w ~/ 10; x < st.w - st.w ~/ 10; x++) {
      if (st.rgba![(y * st.w + x) * 4 + 3] != 0) gaps++;
    }
    expect(gaps, 0);
  });
}
