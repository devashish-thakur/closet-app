// The straight-photo verdicts are worked out once, when a piece is cut out, and kept with it (so
// the closet can say at a glance what can be tried on). When the check changes, the kept ones
// are worked out again, once, in the background — otherwise a piece kept before (or before the
// check existed) would keep offering "Try it on" for a photo the try-on then refuses.
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, mapEquals;

import '../store/app_store.dart';
import 'scene.dart' show straightIssuesOfCutout;

/// Bump when `straightIssues` changes what it refuses or how it keeps it (2: folded tops; 3:
/// kept apart, for strapless tops).
const straightCheckVersion = 3;

Future<void> recheckStraight(AppStore s) async {
  if (s.setting<int>('straightCheck', 0) >= straightCheckVersion) return;
  Map<String, String>? fresh(Map<String, String> m) => m.isEmpty ? null : m;
  for (final id in [for (final it in s.items) if (it.image != null) it.id]) {
    final before = s.item(id);
    final key = before?.image;
    if (before == null || key == null) continue;
    try {
      final png = await s.blob(key);
      if (png == null) continue;
      final m = fresh(await straightIssuesOfCutout(png, joints: before.joints, w: before.imageW, h: before.imageH));
      // (read again: the person may have changed it meanwhile)
      final now = s.item(id);
      if (now == null || now.image != key || mapEquals(now.straightIssues, m)) continue;
      now.straightIssues = m;
      s.putItems([now]);
    } catch (e) {
      debugPrint('Could not check ${before.name} again: $e');
    }
  }
  for (final lookId in [for (final l in s.looks) l.id]) {
    final look = s.looks.where((l) => l.id == lookId).firstOrNull;
    if (look == null) continue;
    var changed = false;
    for (final p in look.pieces) {
      try {
        final png = await s.blob(p.image);
        if (png == null) continue;
        final m = fresh(await straightIssuesOfCutout(png, joints: p.joints, w: p.w, h: p.h));
        if (mapEquals(p.straightIssues, m)) continue;
        p.straightIssues = m;
        changed = true;
      } catch (e) {
        debugPrint('Could not check ${p.name} again: $e');
      }
    }
    if (changed) s.lookPieceChanged(); // (saved in place: the looks keep their order)
  }
  s.setSetting('straightCheck', straightCheckVersion);
}
