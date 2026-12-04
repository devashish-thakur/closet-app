import 'package:fitted/main.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

void main() {
  testWidgets('the Shop shows combinations even before anything is in the closet', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      await s.loadCatalog();
    });
    s.setSetting('onboarded', true);
    expect(s.items, isEmpty);
    shellTab.value = 2; // Shop
    await t.pumpWidget(FittedApp(store: s));
    for (var i = 0; i < 20 && find.text('More looks for you').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Shop looks'), findsOneWidget);
    expect(find.text('More looks for you'), findsOneWidget);
    // all from the shop: priced, not "You own 0 of 3"
    expect(find.textContaining('You own 0'), findsNothing);
    expect(find.textContaining(RegExp(r'pieces · ₹')), findsWidgets);
    await t.runAsync(s.flush);
  });
}
