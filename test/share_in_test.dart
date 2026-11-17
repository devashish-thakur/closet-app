// Something shared into Fitted from another app opens as a look.
import 'package:fitted/logic/linkimport.dart';
import 'package:fitted/main.dart';
import 'package:fitted/nav.dart';
import 'package:fitted/screens/import.dart';
import 'package:fitted/screens/onboarding.dart';
import 'package:fitted/share_in.dart';
import 'package:fitted/store/app_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

void main() {
  const channel = MethodChannel('fitted/share');
  final realGet = pageGet;
  tearDown(() {
    pageGet = realGet;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('a shared shop link opens "Look from a picture" with the link, even before onboarding', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    // the page will not open here: the screen says so, with the link filled in
    pageGet = (url, headers) async => http.Response('no', 403);
    var taken = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'take') return null;
      taken++;
      return taken == 1 ? {'text': 'Loved this on Myntra! https://www.myntra.com/shirts/123', 'picture': null} : null;
    });
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      await seedSample(s);
    });
    await t.pumpWidget(FittedApp(store: s));
    await settle(t);
    await t.runAsync(() => takeShared(s));
    await settle(t);
    await settle(t);
    expect(find.byType(AddLookScreen), findsOneWidget);
    expect(find.text('https://www.myntra.com/shirts/123'), findsOneWidget);
    expect(find.textContaining('Myntra did not let the app read that page'), findsOneWidget);
    expect(s.onboarded, isTrue); // sharing in is a way to start
    expect(navigatorKey.currentState!.canPop(), isTrue);
    // nothing more shared: nothing happens
    await t.runAsync(() => takeShared(s));
    await settle(t);
    expect(find.byType(AddLookScreen), findsOneWidget);
    await t.runAsync(s.flush);
  });

  testWidgets('shared text without a link, or nothing at all, opens nothing', (t) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => {'text': 'just words', 'picture': null});
    final s = AppStore(storage: MemStorage());
    await t.runAsync(s.load);
    s.setSetting('onboarded', true);
    await t.pumpWidget(FittedApp(store: s));
    await settle(t);
    await t.runAsync(() => takeShared(s));
    await settle(t);
    expect(find.byType(AddLookScreen), findsNothing);
    await t.runAsync(s.flush);
  });
}
