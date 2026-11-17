// Try it on: one full-body photo of the user, with closet pieces (or a look's pieces) fitted over it.
import 'dart:async';
import 'dart:isolate';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../engine/engine.dart' show decodeForEngine;
import '../engine/imageops.dart';
import '../engine/pipeline.dart' show cropImage;
import '../models.dart';
import '../store/app_store.dart';
import '../tryon/fit.dart';
import '../tryon/pose.dart';
import '../tryon/scene.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

part 'tryon/capture.dart';

/// A photo read as a possible try-on photo.
class BodyRead {
  final RGBImage img;
  final BodyPose? pose;
  final String? problem; // what to fix, or null when it works as it is
  BodyRead(this.img, this.pose, this.problem);
}

Future<BodyRead> readBody(Uint8List bytes) async {
  final img = await decodeForEngine(bytes, 1280);
  final pose = await poseFinder(img);
  return BodyRead(img, pose, tryOnPoseProblem(pose));
}

Uint8List _jpg(int w, int h, Uint8List rgb) => im.encodeJpg(im.Image.fromBytes(width: w, height: h, bytes: rgb.buffer, numChannels: 3), quality: 88);

/// Keep [r] as the try-on photo (needs a pose), cropped to the person.
Future<void> keepBody(AppStore s, BodyRead r) async {
  final joints = r.pose!.joints;
  final (x0, y0, w, h) = bodyBox(r.img.w, r.img.h, joints);
  final rgb = cropImage(r.img, x0, y0, x0 + w, y0 + h).rgb;
  final jpg = kIsWeb ? _jpg(w, h, rgb) : await Isolate.run(() => _jpg(w, h, rgb));
  final key = await s.putBlob(jpg, 'jpg');
  await s.setTryOnBody(TryOnBody(key, w, h, jointsToList([for (final p in joints) V2(p.x - x0, p.y - y0)])));
}

/// Pick a photo from the gallery as the try-on photo. True when one was kept.
Future<bool> chooseBodyPhoto(BuildContext context) async {
  Uint8List bytes;
  try {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (f == null) return false;
    bytes = await f.readAsBytes();
  } catch (_) {
    if (context.mounted) context.toast('Could not open your photos');
    return false;
  }
  if (!context.mounted) return false;
  final store = context.storeRead;
  BodyRead r;
  try {
    r = await readBody(bytes);
  } catch (e) {
    debugPrint('Reading the try-on photo failed: $e');
    if (context.mounted) context.toast('Could not read that photo');
    return false;
  }
  if (!context.mounted) return false;
  if (r.pose == null) {
    context.toast('No one found in that photo — choose one that shows all of you');
    return false;
  }
  if (r.problem != null) {
    final use = await confirm(context, 'This photo may not fit well', '${r.problem}. Clothes sit best on a photo of you standing straight, facing the camera, head to feet.', ok: 'Use it anyway');
    if (!use) return false;
  }
  await keepBody(store, r);
  return true;
}

class TryOnScreen extends StatefulWidget {
  /// Closet item ids to wear, or a saved look.
  final List<String> ids;
  final String? lookId;
  const TryOnScreen({super.key, this.ids = const [], this.lookId});
  @override
  State<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends State<TryOnScreen> {
  TryOnScene? scene;
  String? _builtFor; // what the scene on screen was made from
  Object? error;
  bool busy = false;
  final off = <String>{}; // pieces taken off (by image key)
  final shareKey = GlobalKey();

  @override
  void dispose() {
    scene?.dispose();
    super.dispose();
  }

  List<TryPiece> _pieces(AppStore s) {
    final look = widget.lookId == null ? null : s.look(widget.lookId!);
    if (look != null) return [for (final p in look.pieces) TryPiece.look(p)];
    return [
      for (final id in widget.ids)
        if (s.item(id) case final it? when it.image != null) TryPiece.item(it),
    ];
  }

  Future<void> _build(AppStore s, TryOnBody body, List<TryPiece> pieces, String tag) async {
    _builtFor = tag;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final next = await buildTryOn(body, pieces, s.blob);
      if (!mounted || _builtFor != tag) {
        next.dispose();
        return;
      }
      final old = scene;
      setState(() {
        scene = next;
        busy = false;
      });
      old?.dispose();
    } catch (e) {
      debugPrint('Try-on failed: $e');
      if (mounted && _builtFor == tag) {
        setState(() {
          error = e;
          busy = false;
        });
      }
    }
  }

  Future<void> _share() async {
    final sc = scene;
    if (sc == null) return;
    try {
      final anchor = shareAnchor(context, shareKey);
      final png = await sc.png();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: 'fitted-try-on.png')],
          text: 'Tried on with Fitted',
          sharePositionOrigin: anchor,
        ),
      );
    } catch (_) {
      if (mounted) context.toast('Could not share this picture');
    }
  }

  Future<void> _newPhoto() async {
    final how = await showFSheet<int>(
      context,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Your try-on photo', style: T.h2),
          const SizedBox(height: 6),
          Text('One photo of you, head to feet. It stays on this phone.', style: T.smallMuted),
          const SizedBox(height: 10),
          ListRow(icon: I.camera, title: 'Take a new one', subtitle: 'Hands-free, with a pose guide', chevron: true, onTap: () => Navigator.pop(c, 0)),
          ListRow(icon: I.photo, title: 'Choose from your photos', chevron: true, onTap: () => Navigator.pop(c, 1)),
        ],
      ),
    );
    if (how == null || !mounted) return;
    if (how == 0) {
      await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BodyCaptureScreen()));
    } else {
      await chooseBodyPhoto(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final body = s.tryOnBody;
    final all = _pieces(s);
    final names = all.map((p) => p.name).join(' · ');
    final header = Row(
      children: [
        const BackBtn(),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Try it on', style: T.h2),
              if (names.isNotEmpty) Text(names, style: T.smallMuted, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ],
    );
    if (body == null) {
      return Screen(
        children: [
          header,
          FCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.accessibility_new_rounded, size: 44, color: T.accent),
                const SizedBox(height: 10),
                Text('See it on you', style: T.h2, textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text(
                  'Take one full-body photo. Fitted places your clothes on it, in layers. It is done on your phone — the photo never leaves it.',
                  style: T.smallMuted,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                for (final (icon, text) in const [
                  (Icons.stay_current_portrait_rounded, 'Prop the phone up about waist high, two to three steps away'),
                  (Icons.accessibility_rounded, 'Stand straight, facing it, arms a little away from your sides'),
                  (Icons.checkroom_rounded, 'Wear something close-fitting, so it does not show around the clothes'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 20, color: T.muted),
                        const SizedBox(width: 10),
                        Expanded(child: Text(text, style: T.small)),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Btn(
                  'Take the photo',
                  block: true,
                  icon: I.camera,
                  onTap: () => Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BodyCaptureScreen())),
                ),
                const SizedBox(height: 10),
                Btn('Choose from your photos', block: true, kind: BtnKind.ghost, icon: I.photo, onTap: () => chooseBodyPhoto(context)),
              ],
            ),
          ),
        ],
      );
    }
    final on = all.where((p) => !off.contains(p.image)).toList();
    final tag = '${body.photo}|${on.map((p) => p.image).join(',')}';
    if (tag != _builtFor) {
      // (after this frame: building changes state)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && tag != _builtFor) _build(s, body, on, tag);
      });
    }
    final sc = scene;
    final notShown = sc?.left ?? const <TryPiece>[];
    return Screen(
      bottom: ActionBar(
        children: [
          Btn('New photo', kind: BtnKind.ghost, onTap: _newPhoto),
          const SizedBox(width: 10),
          Expanded(
            child: Btn('Share picture', key: shareKey, block: true, icon: Icons.ios_share_rounded, onTap: sc == null ? null : _share),
          ),
        ],
      ),
      children: [
        header,
        ClipRRect(
          borderRadius: BorderRadius.circular(T.radius),
          child: AspectRatio(
            aspectRatio: body.w / body.h,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(color: T.fill),
                if (sc != null)
                  Semantics(
                    image: true,
                    label: 'You wearing ${on.map((p) => p.name).join(', ')}',
                    child: CustomPaint(painter: TryOnPainter(sc)),
                  ),
                if (busy || (sc == null && error == null)) Center(child: CircularProgressIndicator(color: T.accent, strokeWidth: 3)),
                if (error != null && sc == null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text('Could not make this picture. Try a new photo.', style: T.small, textAlign: TextAlign.center),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (all.isEmpty)
          Text('Nothing here has a cutout to try on yet.', style: T.smallMuted)
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in all)
                if (tryOnLayer(p.category) >= 0)
                  FChip(
                    p.name,
                    on: !off.contains(p.image),
                    onTap: () => setState(() => off.contains(p.image) ? off.remove(p.image) : off.add(p.image)),
                  ),
            ],
          ),
          if (notShown.isNotEmpty) Text('Not shown: ${notShown.map((p) => p.name).join(', ')} (shoes and accessories are not placed yet)', style: T.tinyMuted),
          Text('A preview: your clothes are placed on your photo. They do not drape or fold the way fabric does on you.', style: T.tinyMuted),
        ],
      ],
    );
  }
}
