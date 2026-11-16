import 'package:flutter_test/flutter_test.dart';

/// Lets real background work (isolates) finish, then settles animations.
Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  await t.pump();
  await t.pumpAndSettle();
}
