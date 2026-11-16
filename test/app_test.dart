import 'package:fitted/main.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

import 'dart:ui' show Size;

import 'logic_test.dart' show MemStorage;

void main() {
  testWidgets('onboarding with the sample closet, then every tab', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    final store = AppStore(storage: MemStorage());
    await t.runAsync(store.load);
    await t.pumpWidget(FittedApp(store: store));
    await settle(t);
    expect(find.text('Your whole closet, from photos you already have'), findsOneWidget);
    await t.ensureVisible(find.text('Explore with sample clothes'));
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.text('Explore with sample clothes'));
      for (var i = 0; i < 30 && !store.onboarded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    await settle(t);
    expect(find.text('My closet'), findsOneWidget);
    expect(store.items.length, 13);
    shellTab.value = 1;
    await settle(t);
    expect(find.text('Why this works'), findsOneWidget);
    shellTab.value = 2;
    await settle(t);
    expect(find.text('Shop looks'), findsOneWidget);
    shellTab.value = 3;
    await settle(t);
    expect(find.text('Your colours'), findsOneWidget);
    // going back to an earlier tab shows it, and only it
    shellTab.value = 0;
    await settle(t);
    expect(find.text('My closet'), findsOneWidget);
    expect(find.text('Your colours'), findsNothing);
    await t.runAsync(store.flush);
  });
}
