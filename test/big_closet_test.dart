import 'dart:ui' show Size;

import 'package:fitted/engine/colors.dart';
import 'package:fitted/logic/outfits.dart';
import 'package:fitted/main.dart';
import 'package:fitted/models.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/closet.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

void main() {
  testWidgets('a 300-piece closet builds only the tiles on screen', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(s.load);
    s.setSetting('onboarded', true);
    s.putItems([
      for (var i = 0; i < 300; i++)
        Item(
          id: 'i$i',
          createdAt: i,
          name: 'Piece $i',
          category: Category.values[i % 5],
          colours: [colourInfoOf(colourOf(name: palette[i % palette.length].name, hex: palette[i % palette.length].hex))],
          occasions: [if (i % 3 == 0) 'Office' else 'Weekend'],
        ),
    ]);
    await t.pumpWidget(FittedApp(store: s));
    await t.pumpAndSettle();
    final built = find.byType(ItemTile, skipOffstage: false).evaluate().length;
    expect(built, lessThan(40));
    // Today works the outfits out on another thread for a closet this size, then shows them
    shellTab.value = 1;
    outfitsView.value = 0;
    await settle(t);
    expect(find.text('Wear this'), findsOneWidget);
    // a new occasion shows that occasion's top pick, not the one on screen before
    s.setSetting('todayOccasionDate', todayISO());
    s.setSetting('todayOccasion', 'Weekend');
    // (a placeholder shimmers while the new picks are worked out on another thread)
    await t.pump();
    for (var k = 0; k < 40 && find.bySemanticsLabel('Finding outfits').evaluate().isNotEmpty; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
    }
    await t.pump(const Duration(milliseconds: 500));
    final best = generate(s.available, s.outfitContext).first.pieces.map((p) => p.name).join(' · ');
    expect(find.text(best), findsOneWidget);
    await t.runAsync(s.flush);
  });
}
