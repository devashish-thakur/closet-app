// Things shared into Fitted from other apps (Android's share sheet): a link from a shop or
// Instagram, or a picture. They open "Look from a picture" with the link or picture filled in.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'logic/linkimport.dart';
import 'nav.dart';
import 'screens/import.dart';
import 'store/app_store.dart';

const _channel = MethodChannel('fitted/share');

/// Start listening for shared links and pictures (does nothing where there is no share sheet hook).
void listenForShares(AppStore store) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'shared') unawaited(takeShared(store));
  });
  unawaited(takeShared(store));
}

/// Ask the phone for whatever was shared and open it as a look.
Future<void> takeShared(AppStore store) async {
  Map<Object?, Object?>? m;
  try {
    m = await _channel.invokeMethod<Map<Object?, Object?>>('take');
  } catch (e) {
    debugPrint('Nothing shared: $e');
    return;
  }
  if (m == null) return;
  final text = m['text'] as String?;
  final picture = m['picture'] as Uint8List?;
  final link = text == null ? null : linkIn(text);
  if (picture == null && link == null) return;
  // wait for the closet to be read (a share can start the app)
  if (!store.loaded) {
    final ready = Completer<void>();
    void check() {
      if (store.loaded && !ready.isCompleted) ready.complete();
    }

    store.addListener(check);
    await ready.future;
    store.removeListener(check);
  }
  if (!store.onboarded) store.setSetting('onboarded', true); // sharing in is a way to start
  // after the first frame, so the home screen is underneath
  WidgetsBinding.instance.addPostFrameCallback((_) {
    navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => AddLookScreen(link: link?.toString(), picture: picture)));
  });
  WidgetsBinding.instance.scheduleFrame();
}
