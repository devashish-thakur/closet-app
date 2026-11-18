// Try it on: one full-body photo of the user, with closet pieces (or a look's pieces) fitted over it.
import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../engine/engine.dart' show CutoutEngine, decodeForEngine;
import '../engine/imageops.dart';
import '../engine/pipeline.dart' show cropImage;
import '../models.dart';
import '../store/app_store.dart';
import '../tryon/compose.dart' show isClothesKind, topLooseness;
import '../tryon/fit.dart';
import '../tryon/frames.dart';
import '../tryon/live.dart';
import '../tryon/pose.dart';
import '../tryon/scene.dart';
import '../tryon/straight.dart' show straightFix;
import '../ui/pose_figure.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'outfits.dart' show logOutfit;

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

/// Keep [r] as the try-on photo (needs a pose), cropped to the person. The clothes the person
/// has on are then worked out in the background (see [prepareBody]).
Future<void> keepBody(AppStore s, BodyRead r) async {
  final joints = r.pose!.joints;
  final (x0, y0, w, h) = bodyBox(r.img.w, r.img.h, joints);
  final crop = cropImage(r.img, x0, y0, x0 + w, y0 + h);
  final rgb = crop.rgb;
  final jpg = kIsWeb ? _jpg(w, h, rgb) : await Isolate.run(() => _jpg(w, h, rgb));
  final key = await s.putBlob(jpg, 'jpg');
  final head = r.pose!.head, hands = r.pose!.hands;
  await s.setTryOnBody(
    TryOnBody(
      key,
      w,
      h,
      jointsToList([for (final p in joints) V2(p.x - x0, p.y - y0)]),
      head: head.length == 5 ? jointsToList([for (final p in head) V2(p.x - x0, p.y - y0)]) : null,
      hands: hands.length == 6 ? jointsToList([for (final p in hands) V2(p.x - x0, p.y - y0)]) : null,
    ),
  );
  // phones do this in the background straight away; a browser has one thread, so the try-on
  // screen starts it once the first picture is up
  if (!kIsWeb) unawaited(prepareBody(s, crop));
}

/// Where the person's own clothes are in a try-on photo (tests swap in a fake).
Future<Uint8List> Function(RGBImage img) clothesMapper = CutoutEngine.instance.clothesMap;

/// True while the clothes in a try-on photo are being worked out.
final bodyPreparing = ValueNotifier<bool>(false);
final _preparing = <String>{}; // photo keys being worked on

/// Is the clothes pass running for this photo?
bool preparingBody(String photo) => _preparing.contains(photo);

Uint8List _png(int w, int h, Uint8List rgba) => im.encodePng(im.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4), level: 1);

/// Work out the clothes the person wears in the try-on photo, so new clothes can cover them.
/// [img] is the stored photo (read from storage when not given). If the photo is replaced
/// meanwhile, the result is dropped and the new photo is worked on instead; if it fails, the
/// try-on simply does without it.
Future<void> prepareBody(AppStore s, [RGBImage? img]) async {
  final body = s.tryOnBody;
  if (body == null || body.clothes != null || _preparing.contains(body.photo)) return;
  _preparing.add(body.photo);
  bodyPreparing.value = true;
  try {
    var photo = img;
    if (photo == null) {
      final bytes = await s.blob(body.photo);
      if (bytes == null) return;
      photo = await decodeForEngine(bytes, math.max(body.w, body.h));
    }
    if (photo.w != body.w || photo.h != body.h) return;
    final map = await clothesMapper(photo);
    final w = photo.w, h = photo.h;
    final png = kIsWeb ? _png(w, h, map) : await Isolate.run(() => _png(w, h, map));
    if (s.tryOnBody?.photo != body.photo) return; // a new photo came in meanwhile
    final key = await s.putBlob(png, 'png');
    final now = s.tryOnBody; // (checked again: saving took a moment)
    if (now == null || now.photo != body.photo || now.clothes != null) {
      await s.storage.deleteBlob(key).catchError((Object _) {});
      return;
    }
    final loose = (topLooseness(w, h, map, jointsFromList(body.joints)) ?? 0) > 1.6;
    await s.setTryOnBody(now.withClothes(key, loose: loose));
  } catch (e) {
    debugPrint('Could not find the clothes in the try-on photo: $e');
  } finally {
    _preparing.remove(body.photo);
    bodyPreparing.value = _preparing.isNotEmpty;
    // a newer photo that came in while this one was being worked on
    final latest = s.tryOnBody;
    if (latest != null && latest.photo != body.photo && latest.clothes == null) unawaited(prepareBody(s));
  }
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
    // one pose only: the one every garment is fitted for. A photo in any other is not used.
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: T.card,
        title: Text('This photo is not in the try-on pose', style: T.h2.copyWith(fontSize: 20)),
        content: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PoseFigure(color: T.accent, height: 104),
            const SizedBox(width: 14),
            Expanded(child: Text('${r.problem}.\n\n$tryOnPoseSteps', style: T.small)),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Choose another'))],
      ),
    );
    return false;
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
  final added = <String>[]; // closet items put on as well (ids)
  bool _prepareSoon = false; // the clothes pass is about to start
  String? _pending; // the picture asked for (built after a short pause)
  Timer? _debounce;
  final _prepared = PieceCache(); // garments ready to fit, kept while the screen is open
  final shareKey = GlobalKey();

  @override
  void dispose() {
    _debounce?.cancel();
    scene?.dispose();
    _prepared.dispose();
    super.dispose();
  }

  List<TryPiece> _pieces(AppStore s) {
    final look = widget.lookId == null ? null : s.look(widget.lookId!);
    final ids = [...widget.ids, ...added];
    return [
      if (look != null)
        for (final p in look.pieces) TryPiece.look(p, adjust: FitAdjust.of(s.settings, p.image)),
      for (final id in ids)
        if (s.item(id) case final it? when it.image != null) TryPiece.item(it, adjust: FitAdjust.of(s.settings, it.image!)),
    ];
  }

  /// Nudge how each garment sits: up or down, bigger or smaller, longer or shorter.
  Future<void> _adjust(List<TryPiece> pieces) async {
    final s = context.storeRead;
    await showFSheet<void>(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) {
          void change(TryPiece p, FitAdjust a) {
            final all = Map<String, dynamic>.from((s.settings['tryOnAdjust'] as Map?) ?? {});
            a.isNone ? all.remove(p.image) : all[p.image] = a.toJson();
            s.setSetting('tryOnAdjust', all);
            set(() {});
          }

          Widget stepper(String label, String less, String more, int v, void Function(int) on) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(child: Text(label, style: T.small)),
                IconBtn(Icons.remove_rounded, label: less, size: 36, onTap: v <= -FitAdjust.limit ? null : () => on(v - 1)),
                SizedBox(
                  width: 34,
                  child: Text(v == 0 ? '0' : (v > 0 ? '+$v' : '$v'), textAlign: TextAlign.center, style: T.b14),
                ),
                IconBtn(Icons.add_rounded, label: more, size: 36, onTap: v >= FitAdjust.limit ? null : () => on(v + 1)),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Adjust the fit', style: T.h2),
              const SizedBox(height: 4),
              Text('If a piece sits a little off, nudge it. It is kept for that piece.', style: T.smallMuted),
              const SizedBox(height: 12),
              for (final p in pieces.where((p) => isClothesKind(p.kind)))
                Builder(
                  builder: (_) {
                    final a = FitAdjust.of(s.settings, p.image);
                    return FCard(
                      padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(p.name, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis)),
                              if (!a.isNone) Btn('Reset', kind: BtnKind.link, small: true, onTap: () => change(p, FitAdjust.none)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          stepper('Higher or lower', 'Lower ${p.name}', 'Raise ${p.name}', a.up, (v) => change(p, a.copyWith(up: v))),
                          stepper('Size', 'Smaller ${p.name}', 'Bigger ${p.name}', a.size, (v) => change(p, a.copyWith(size: v))),
                          stepper('Length', 'Shorter ${p.name}', 'Longer ${p.name}', a.length, (v) => change(p, a.copyWith(length: v))),
                        ],
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  /// Put on something from the closet too (a shop jacket over your own tee).
  Future<void> _addFromCloset() async {
    final s = context.storeRead;
    final have = _pieces(s).map((p) => p.image).toSet();
    final choices = s.itemsNewestFirst.where((it) => it.image != null && tryOnLayer(it.category, it.style) >= 0 && !have.contains(it.image)).toList();
    if (choices.isEmpty) {
      context.toast('Add clothes from your photos first — then you can try them on together');
      return;
    }
    final id = await showFSheet<String>(
      context,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Wear it with', style: T.h2),
          const SizedBox(height: 12),
          Grid2(
            children: [
              for (final it in choices.take(40))
                Pressable(
                  onTap: () => Navigator.pop(c, it.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 120,
                        decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(16)),
                        padding: const EdgeInsets.all(8),
                        alignment: Alignment.center,
                        child: ItemArt(item: it, size: 104),
                      ),
                      const SizedBox(height: 6),
                      Text(it.name, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    if (id != null && mounted) setState(() => added.add(id));
  }

  Future<void> _build(AppStore s, TryOnBody body, List<TryPiece> pieces, String tag) async {
    _builtFor = tag;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final next = await buildTryOn(body, pieces, s.blob, plain: s.setting<bool>('tryOnPlain', false), cache: _prepared);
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
          ListRow(icon: I.camera, title: 'Take a new one', subtitle: 'Hands-free: see the clothes on you live', chevron: true, onTap: () => Navigator.pop(c, 0)),
          ListRow(icon: I.photo, title: 'Choose from your photos', chevron: true, onTap: () => Navigator.pop(c, 1)),
        ],
      ),
    );
    if (how == null || !mounted) return;
    if (how == 0) {
      final s = context.storeRead;
      final pieces = _pieces(s).where((p) => !off.contains(p.image)).toList();
      await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BodyCaptureScreen(pieces: pieces)));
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
    // the closet pieces being worn here (a look's pieces count once they are in the closet)
    final look = widget.lookId == null ? null : s.look(widget.lookId!);
    final wearIds = <String>{
      for (final p in look?.pieces ?? const <LookPiece>[])
        if (p.itemId != null && s.item(p.itemId!) != null && !off.contains(p.image)) p.itemId!,
      for (final id in [...widget.ids, ...added])
        if (s.item(id) case final it? when !off.contains(it.image)) id,
    }.toList();
    final wornToday = wearIds.isNotEmpty && wearIds.every((id) => s.wearOn(todayISO())?.itemIds.contains(id) ?? false);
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
        if (wearIds.isNotEmpty && body != null)
          IconBtn(
            wornToday ? I.check : Icons.event_available_rounded,
            label: wornToday ? 'Worn today' : 'Wear today',
            fg: wornToday ? T.okInk : null,
            onTap: wornToday ? null : () => logOutfit(context, s, s.resolve(wearIds)),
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
                Center(child: PoseFigure(color: T.accent, height: 112)),
                const SizedBox(height: 10),
                Text('See it on you', style: T.h2, textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text(
                  'Take one full-body photo, standing like this. Every piece is fitted to this one pose, so a photo in any other is not used. Fitted places your clothes on it, in layers, on your phone — the photo never leaves it.',
                  style: T.smallMuted,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                for (final (icon, text) in const [
                  (Icons.stay_current_portrait_rounded, 'Prop the phone up about waist high, two to three steps away'),
                  (Icons.accessibility_rounded, 'Stand straight, facing it: arms straight and a little away from your sides, legs straight, feet a little apart'),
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
                  onTap: () => Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BodyCaptureScreen(pieces: all))),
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
    final plain = s.setting<bool>('tryOnPlain', false);
    final tag = '${body.photo}|${body.clothes}|$plain|${on.map((p) => '${p.image}:${p.style}:${p.adjust}').join(',')}';
    if (tag != _builtFor && tag != _pending) {
      // after this frame (building changes state); a moment later when a picture is up already, so
      // quick taps (adjusting the fit, taking pieces off) make one new picture, not one each
      _pending = tag;
      _debounce?.cancel();
      _debounce = Timer(scene == null ? Duration.zero : const Duration(milliseconds: 250), () {
        if (mounted && tag == _pending && tag != _builtFor) _build(s, body, on, tag);
      });
    }
    // a photo kept before the clothes in it were worked out (or while that failed): do it now,
    // once the first picture is showing
    if (body.clothes == null && !preparingBody(body.photo) && scene != null && !busy && !_prepareSoon) {
      // (a moment after the picture shows: in a browser this work holds the page up while it runs)
      _prepareSoon = true;
      Future<void>.delayed(kIsWeb ? const Duration(milliseconds: 1500) : Duration.zero, () {
        _prepareSoon = false;
        if (mounted) unawaited(prepareBody(s));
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
                    label: 'You wearing ${on.where((p) => sc.shown.any((d) => d.image == p.image)).map((p) => p.name).join(', ')}',
                    child: CustomPaint(painter: TryOnPainter(sc)),
                  ),
                if (busy || (sc == null && error == null)) Center(child: CircularProgressIndicator(color: T.accent, strokeWidth: 3)),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 10,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: bodyPreparing,
                    builder: (context, preparing, _) => AnimatedOpacity(
                      opacity: preparing && sc != null ? 1 : 0,
                      duration: const Duration(milliseconds: 250),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(99)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                              const SizedBox(width: 8),
                              Text('Fitting to your photo…', style: T.tiny.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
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
                if (p.kind >= 0)
                  FChip(
                    p.name,
                    on: !off.contains(p.image),
                    onTap: () => setState(() => off.contains(p.image) ? off.remove(p.image) : off.add(p.image)),
                  ),
              FChip('Add from closet', leading: Icon(I.plus, size: 16, color: T.ink), onTap: _addFromCloset),
              if (on.any((p) => isClothesKind(p.kind)))
                FChip('Adjust fit', leading: Icon(Icons.tune_rounded, size: 16, color: T.ink), onTap: () => _adjust(on)),
              // a lookbook picture: the person on a plain background (once the photo's clothes are known)
              if (body.clothes != null)
                FChip(
                  'Plain background',
                  on: plain,
                  leading: Icon(Icons.wallpaper_rounded, size: 16, color: plain ? T.onPrimary : T.ink),
                  onTap: () => s.setSetting('tryOnPlain', !plain),
                ),
            ],
          ),
          // garments whose photo is not straight are not fitted: say why, and what to do
          for (final p in notShown.where((p) => sc!.notStraight.containsKey(p.image)))
            Banner2("${p.name} can't be tried on: its photo is not straight — ${sc!.notStraight[p.image]}. $straightFix", tone: Tone.warn, icon: I.info),
          if (notShown.any((p) => !sc!.notStraight.containsKey(p.image)))
            Text(
              'Not shown: ${notShown.where((p) => !sc!.notStraight.containsKey(p.image)).map((p) => p.name).join(', ')} (an accessory needs its kind set on the item; a hat, earrings or a ring need a try-on photo taken in this version)',
              style: T.tinyMuted,
            ),
          if (body.loose)
            Banner2(
              'The top in your photo is loose, so it can show around the new clothes. A photo in a close-fitting top gives a cleaner picture.',
              tone: Tone.warn,
              icon: I.info,
              trailing: Btn('New photo', kind: BtnKind.link, small: true, onTap: _newPhoto),
            ),
          // a strapless or cropped top over the person's own T-shirt: the T-shirt still shows
          if (sc != null && sc.ownTopShows)
            Banner2(
              'Your own top shows where the new one leaves you bare. For tops that show your shoulders or middle, take your try-on photo in a fitted tank top.',
              tone: Tone.warn,
              icon: I.info,
              trailing: Btn('New photo', kind: BtnKind.link, small: true, onTap: _newPhoto),
            ),
          Text('A preview: your clothes are placed on your photo. They do not drape or fold the way fabric does on you.', style: T.tinyMuted),
        ],
      ],
    );
  }
}
