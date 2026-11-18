import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/colors.dart';
import '../engine/engine.dart';
import '../logic/linkimport.dart';
import '../logic/outfits.dart';
import '../logic/recreate.dart';
import '../logic/shop.dart' show money;
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import '../tryon/scene.dart' show tryOnLayer;
import '../tryon/straight.dart' show isStrapless, keptIssues, straightIssueFor;
import '../ui/pose_figure.dart' show StraightPhotoGuide;
import '../ui/theme.dart';
import '../ui/widgets.dart';

part 'import/queue.dart';
part 'import/photos.dart';
part 'import/scan.dart';
part 'import/widgets.dart';
part 'import/looks.dart';

/// Give an existing item (a sample, or one bought through the app) a real cutout from a photo.
Future<void> addPhotoToItem(BuildContext context, Item item) async {
  final source = await showFSheet<bool>(
    context,
    (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Photo of ${item.name.toLowerCase()}', style: T.h2),
        const SizedBox(height: 6),
        Text('Lay it flat or wear it — it is cut out on your phone.', style: T.smallMuted),
        const SizedBox(height: 10),
        ListRow(icon: I.camera, title: 'Take a photo', chevron: true, onTap: () => Navigator.pop(c, true)),
        ListRow(icon: I.photo, title: 'Choose from your photos', chevron: true, onTap: () => Navigator.pop(c, false)),
      ],
    ),
  );
  if (source == null || !context.mounted) return;
  Uint8List bytes;
  try {
    final f = await ImagePicker().pickImage(source: source ? ImageSource.camera : ImageSource.gallery, requestFullMetadata: false);
    if (f == null) return;
    bytes = await f.readAsBytes();
  } catch (e) {
    if (context.mounted) context.toast('Could not open the camera or photos');
    return;
  }
  if (!context.mounted) return;
  final store = context.storeRead;
  final progress = ValueNotifier<(String, double)>(('Starting', 0));
  final nav = Navigator.of(context);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      // Back must not close it: the pop below would then close the screen underneath instead
      builder: (c) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: T.card,
          content: ValueListenableBuilder<(String, double)>(
            valueListenable: progress,
            builder: (c, v, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${v.$1}…', style: T.small.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                ProgressBar(v.$2),
                const SizedBox(height: 10),
                Text('Cut out on your phone — the photo never leaves it', style: T.tinyMuted),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  CutoutResult? r;
  try {
    r = await cutoutProcessor(bytes, onProgress: (s, f) => progress.value = (s, f));
  } catch (_) {}
  nav.pop();
  if (!context.mounted) return;
  if (r == null || r.garments.isEmpty) {
    context.toast(r == null ? 'Could not cut out that photo — try another' : 'No garment found — try a photo with the piece in full view');
    return;
  }
  // the garment that matches the item's category comes first
  final gs = [...r.garments]..sort((a, b) => ((_labelToCat[b.label] == item.category) ? 1 : 0) - ((_labelToCat[a.label] == item.category) ? 1 : 0));
  CutoutGarment? g = gs.first;
  if (gs.length > 1) {
    g = await showFSheet<CutoutGarment>(
      context,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Which one is it?', style: T.h2),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final x in gs)
                Pressable(
                  label: 'Use this cutout',
                  onTap: () => Navigator.pop(c, x),
                  child: SizedBox(
                    width: 110,
                    height: 130,
                    child: Checker(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Image.memory(x.png, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    if (g == null || !context.mounted) return;
  }
  final it = item.copy();
  it.image = await store.putBlob(g.png, 'png');
  it.srcCrop = await store.putBlob(g.src, 'jpg');
  it.imageW = g.w;
  it.imageH = g.h;
  if (g.colours.isNotEmpty) it.colours = g.colours;
  it.notes = g.notes;
  it.patterned = g.patterned;
  it.joints = g.joints; // (the new photo's wearer, if any: not the old one's)
  it.straightIssues = g.straightIssues.isEmpty ? null : g.straightIssues;
  it.arriving = false;
  store.putItems([it]);
  if (context.mounted) {
    context.toast(
      it.notStraight == null ? 'Photo added — ${it.name} now has a real cutout' : 'Photo added, but it is not straight (${it.notStraight}), so ${it.name} cannot be tried on yet',
    );
  }
}

/// An item already in the closet that looks like a new cutout: same category and the same
/// leading colours. Used to warn about adding a piece twice.
Item? similarItem(List<Item> items, Category cat, List<String> colours) {
  if (colours.isEmpty) return null;
  final mine = colours.take(2).toSet();
  for (final it in items) {
    if (it.category != cat || it.colours.isEmpty || it.image == null) continue;
    final theirs = it.colours.take(2).map((c) => c.name).toSet();
    if (it.colours.first.name == colours.first && (mine.length == 1 || theirs.length == 1 || mine.containsAll(theirs))) return it;
  }
  return null;
}

/// Start loading the cutout models while the user is still picking photos (the first time this
/// also copies them out of the app package). Errors surface later, on the first photo.
void _warm() {
  if (cutoutProcessor != CutoutEngine.instance.process) return; // tests use a fake engine
  CutoutEngine.instance.warmUp().catchError((Object _) {});
}

/// What to tell people when a photo could not be cut out.
String cutoutErrorMessage(Object e, {required bool modelsReady}) {
  final raw = e.toString();
  if (!modelsReady) {
    return 'The cutout models could not start on this phone. Close other apps to free memory and try again.';
  }
  if (RegExp('decod|codec|image format|Invalid image', caseSensitive: false).hasMatch(raw)) {
    return 'This photo could not be opened. Try a JPEG or PNG, or take a screenshot of it.';
  }
  if (RegExp('memory|OOM|alloc', caseSensitive: false).hasMatch(raw)) {
    return 'The phone ran out of memory on this photo. Close other apps and try again.';
  }
  final msg = raw.replaceFirst(RegExp(r'^\w*(Exception|Error)\(?'), '');
  return 'Could not cut out this photo. ${msg.length > 120 ? '${msg.substring(0, 120)}…' : msg}';
}
