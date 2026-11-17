import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/colors.dart';
import '../engine/engine.dart';
import '../logic/outfits.dart';
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

const _labelToCat = {'upper': Category.top, 'lower': Category.bottom, 'full': Category.dress, 'item': Category.accessory};
const _defaultStyle = {
  Category.top: 'tee',
  Category.bottom: 'trousers',
  Category.dress: 'dress',
  Category.outer: 'jacket',
  Category.shoes: 'sneakers',
  Category.accessory: 'bag',
};

/// "Navy top", or "Black & beige print bottoms" for a patterned piece.
String defaultName(Category cat, List<String> colours, {bool patterned = false, String? style}) {
  final c = patterned && colours.length > 1 ? '${colours[0]} & ${colours[1].toLowerCase()} print' : (colours.isEmpty ? null : colours.first);
  if (cat == Category.top && style == 'long sleeve') {
    final s = '${c ?? ''} long-sleeve top'.trim();
    return s[0].toUpperCase() + s.substring(1);
  }
  if (cat == Category.bottom && style != null) {
    final s = '${c ?? ''} $style'.trim();
    return s[0].toUpperCase() + s.substring(1);
  }
  return _defaultName(cat, c);
}

String _defaultName(Category cat, String? colour) {
  const noun = {
    Category.top: 'top',
    Category.bottom: 'bottoms',
    Category.dress: 'dress',
    Category.outer: 'jacket',
    Category.shoes: 'shoes',
    Category.accessory: 'item',
  };
  final s = '${colour ?? ''} ${noun[cat]}'.trim();
  return s[0].toUpperCase() + s.substring(1);
}

class Found {
  final String key;
  final CutoutGarment g;
  bool include = true;
  Category category;
  String name;
  String? pngKey, srcKey; // already stored on the phone (kept across restarts until reviewed)
  Found(this.key, this.g, this.category, this.name);

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': g.label,
    'w': g.w,
    'h': g.h,
    'colours': g.colours.map((c) => c.toJson()).toList(),
    'notes': g.notes,
    'patterned': g.patterned,
    'style': g.style,
    'include': include,
    'category': category.name,
    'name': name,
    'png': pngKey,
    'src': srcKey,
  };
}

class PhotoJob {
  /// The photo itself; released once it has been cut out (the thumbnail stays).
  Uint8List? bytes;
  String status = 'waiting'; // waiting | working | done | error
  String stage = 'Waiting';
  double fraction = 0;
  Uint8List? thumb;
  String? message;

  /// How many garments this photo gave.
  int pieces = 0;
  PhotoJob(this.bytes);
}

/// Runs photos through the engine one at a time and collects the garments for review.
/// The cutout engine the screens use (tests swap in a fake).
Future<CutoutResult> Function(Uint8List bytes, {EngineProgress? onProgress}) cutoutProcessor = CutoutEngine.instance.process;

class CutoutQueue extends ChangeNotifier {
  final jobs = <PhotoJob>[];
  final found = <Found>[];
  bool _running = false;
  bool _disposed = false;
  AppStore? _store;

  /// Keep found pieces on the phone until they are reviewed, and bring back any left from last time.
  Future<void> attach(AppStore store) async {
    _store = store;
    final saved = store.settings['pendingImports'];
    if (saved is! List || found.isNotEmpty) return;
    for (final m in saved.whereType<Map>()) {
      final png = await store.blob(m['png'] as String? ?? ''), src = await store.blob(m['src'] as String? ?? '');
      if (png == null || src == null) continue;
      final g = CutoutGarment(
        m['label'] as String,
        png,
        src,
        (m['w'] as num).toInt(),
        (m['h'] as num).toInt(),
        ((m['colours'] as List?) ?? []).map((c) => ColourInfo.fromJson(Map<String, dynamic>.from(c as Map))).toList(),
        ((m['notes'] as List?) ?? []).map((e) => '$e').toList(),
        patterned: m['patterned'] as bool? ?? false,
        style: m['style'] as String?,
      );
      found.add(
        Found(m['key'] as String, g, categoryFrom(m['category'] as String), m['name'] as String)
          ..include = m['include'] as bool? ?? true
          ..pngKey = m['png'] as String
          ..srcKey = m['src'] as String,
      );
    }
    _notify();
  }

  /// Save the review state (names, ticks, categories) so it survives a restart.
  void persist() => _store?.setSetting('pendingImports', found.isEmpty ? null : found.map((f) => f.toJson()).toList());

  PhotoJob? get working => jobs.where((j) => j.status == 'working').firstOrNull;
  bool get busy => jobs.any((j) => j.status == 'working' || j.status == 'waiting');

  void add(List<Uint8List> photos) {
    jobs.addAll(photos.map(PhotoJob.new));
    // may be called while a screen is being built: tell listeners right after
    scheduleMicrotask(() {
      _notify();
      _pump();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Forget finished photos that had no clothes in them.
  void dropEmpty() {
    final before = jobs.length;
    jobs.removeWhere((j) => j.status == 'done' && j.pieces == 0);
    if (jobs.length != before) scheduleMicrotask(_notify);
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    while (!_disposed) {
      final i = jobs.indexWhere((j) => j.status == 'waiting');
      if (i < 0) break;
      final job = jobs[i];
      job.status = 'working';
      _notify();
      try {
        final r = await cutoutProcessor(
          job.bytes!,
          onProgress: (stage, f) {
            job.stage = stage;
            job.fraction = f;
            _notify();
          },
        );
        // store the pieces first; the job only counts as done (and lets go of its photo) once
        // everything is safely written, so a failure can be retried
        final pieces = <Found>[];
        for (var n = 0; n < r.garments.length; n++) {
          final g = r.garments[n];
          final cat = _labelToCat[g.label] ?? Category.top;
          // pieces cut off by the photo's edge start unticked: usually only part of them shows
          final f = Found(uid(), g, cat, defaultName(cat, g.colours.map((c) => c.name).toList(), patterned: g.patterned, style: g.style))
            ..include = !g.notes.contains('partly outside the photo');
          final st = _store;
          if (st != null) {
            f.pngKey = await st.putBlob(g.png, 'png');
            f.srcKey = await st.putBlob(g.src, 'jpg');
          }
          pieces.add(f);
        }
        found.addAll(pieces);
        job.pieces = pieces.length;
        job.status = 'done';
        job.thumb = r.thumb;
        job.bytes = null;
        job.fraction = 1;
        persist();
      } catch (e) {
        job.status = 'error';
        job.message = cutoutErrorMessage(e, modelsReady: cutoutProcessor != CutoutEngine.instance.process || CutoutEngine.instance.ready);
      }
      _notify();
    }
    _running = false;
  }

  /// Put failed photos back in the queue.
  void retryFailed() {
    for (final j in jobs.where((j) => j.status == 'error')) {
      j.status = 'waiting';
      j.message = null;
      j.fraction = 0;
    }
    scheduleMicrotask(() {
      _notify();
      _pump();
    });
  }

  /// Forget finished photos and their pieces (after saving, or to start over).
  void clear() {
    jobs.removeWhere((j) => j.status == 'done' || j.status == 'error');
    if (!busy) jobs.clear();
    // stored images of pieces that were not added are no longer needed
    final st = _store;
    if (st != null) {
      for (final f in found) {
        for (final k in [f.pngKey, f.srcKey]) {
          if (k != null) st.storage.deleteBlob(k);
        }
      }
    }
    found.clear();
    persist();
    _notify();
  }

  Future<int> save(AppStore store, String source) async {
    final chosen = found.where((f) => f.include).toList();
    final now = DateTime.now().millisecondsSinceEpoch;
    final items = <Item>[];
    for (var k = 0; k < chosen.length; k++) {
      final f = chosen[k];
      final png = f.pngKey ?? await store.putBlob(f.g.png, 'png');
      final src = f.srcKey ?? await store.putBlob(f.g.src, 'jpg');
      items.add(
        Item(
          id: uid(),
          createdAt: now - k,
          name: f.name,
          category: f.category,
          style: f.category == _labelToCat[f.g.label] ? (f.g.style ?? _defaultStyle[f.category]) : _defaultStyle[f.category],
          colours: f.g.colours,
          warmth: f.category == Category.outer ? 2 : 1,
          image: png,
          srcCrop: src,
          imageW: f.g.w,
          imageH: f.g.h,
          source: source,
          notes: f.g.notes,
          patterned: f.g.patterned,
        ),
      );
    }
    store.putItems(items);
    found.removeWhere(chosen.contains); // their images now belong to the new items
    persist();
    return items.length;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The one cutout note worth showing a person, in plain words (the engine's own notes are for debugging).
String? cutoutNote(List<String> notes) {
  for (final n in notes) {
    if (n.startsWith('partly outside the photo')) return 'Partly outside the photo';
  }
  for (final n in notes) {
    final m = RegExp(r'reconstructed ([\d.]+)%').firstMatch(n);
    if (m != null && (double.tryParse(m.group(1)!) ?? 0) >= 2) return 'Filled in behind a hand';
  }
  return null;
}

class FoundCard extends StatelessWidget {
  final Found f;
  final VoidCallback onChanged;
  const FoundCard({super.key, required this.f, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final note = cutoutNote(f.g.notes);
    final twin = similarItem(context.store.items, f.category, f.g.colours.map((c) => c.name).toList());
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: f.include ? 1 : 0.7,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: T.card,
          borderRadius: BorderRadius.circular(T.radius),
          border: Border.all(color: f.include ? T.accent : T.line2, width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              label: f.include ? 'Leave out ${f.name}' : 'Include ${f.name}',
              child: GestureDetector(
                onTap: () {
                  f.include = !f.include;
                  onChanged();
                },
                child: SizedBox(
                  width: 84,
                  height: 96,
                  child: Checker(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Image.memory(f.g.png, fit: BoxFit.contain, gaplessPlayback: true),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    initialValue: f.name,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                    onChanged: (v) => f.name = v,
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 40,
                    child: Select<Category>(
                      value: f.category,
                      values: Category.values,
                      label: (c) => catInfo(c).label,
                      onChanged: (c) {
                        f.category = c;
                        onChanged();
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in f.g.colours.take(3))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(color: T.greyPill, borderRadius: BorderRadius.circular(99)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(color: hexColor(c.hex), shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                c.name,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.greyPillInk),
                              ),
                            ],
                          ),
                        ),
                      if (note != null) Pill(note, tone: Tone.warn),
                      if (twin != null) Pill('Looks like your ${twin.name.toLowerCase()}', tone: Tone.accent, icon: I.layers),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: f.include ? T.accent : Colors.white,
                shape: BoxShape.circle,
                border: f.include ? null : Border.all(color: T.borderStrong, width: 1.5),
              ),
              child: f.include ? const Icon(I.check, size: 16, color: Colors.white) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final PhotoJob job;
  const _Thumb(this.job);
  bool get empty => job.status == 'done' && job.pieces == 0;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: job.status == 'done' ? (empty ? 'Photo: no clothes found' : 'Photo: ${plural(job.pieces, 'piece')} found') : 'Photo: ${job.status}',
      child: Container(
        width: 84,
        height: 108,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: job.status == 'error' ? T.danger : (empty ? T.borderStrong : T.accent), width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (job.thumb != null || job.bytes != null) Image.memory(job.thumb ?? job.bytes!, fit: BoxFit.cover, cacheWidth: 200, gaplessPlayback: true),
            if (job.status != 'done' || empty)
              Container(
                color: Color(empty ? 0xA6111114 : 0x73111114),
                alignment: Alignment.center,
                padding: const EdgeInsets.all(6),
                child: Text(
                  empty ? 'No clothes found' : (job.status == 'error' ? 'Failed' : (job.status == 'waiting' ? 'Waiting' : '${(job.fraction * 100).round()}%')),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              )
            else
              Positioned(
                right: 5,
                top: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: T.accent, borderRadius: BorderRadius.circular(99)),
                  child: Text(
                    '${job.pieces}',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<List<Uint8List>> _pick(BuildContext context, {bool camera = false}) async {
  final picker = ImagePicker();
  try {
    final files = camera
        ? [await picker.pickImage(source: ImageSource.camera)].whereType<XFile>().toList()
        : await picker.pickMultiImage(requestFullMetadata: false);
    return [for (final f in files) await f.readAsBytes()];
  } catch (e) {
    if (context.mounted) context.toast('Could not open your photos: $e');
    return [];
  }
}

class ImportPhotos extends StatefulWidget {
  /// Photos to start with (e.g. shared into the app); the picker adds more.
  final List<Uint8List> initial;

  /// Open the photo picker straight away (coming from onboarding).
  final bool autoPick;
  const ImportPhotos({super.key, this.initial = const [], this.autoPick = false});
  @override
  State<ImportPhotos> createState() => _ImportPhotosState();
}

/// The photo import queue lives outside the screen, so cutting out carries on while people
/// browse the app; the Closet shows its progress.
final importQueue = CutoutQueue();

class _ImportPhotosState extends State<ImportPhotos> {
  CutoutQueue get q => importQueue;
  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    q.addListener(_changed);
    if (widget.initial.isNotEmpty) q.add(widget.initial);
    _warm();
    if (widget.autoPick) WidgetsBinding.instance.addPostFrameCallback((_) => _add());
  }

  @override
  void dispose() {
    q.removeListener(_changed);
    q.dropEmpty(); // photos that gave nothing aren't worth showing next time
    super.dispose();
  }

  Future<void> _add() async {
    final photos = await _pick(context);
    if (photos.isNotEmpty) q.add(photos);
  }

  @override
  Widget build(BuildContext context) {
    final working = q.working;
    final n = q.found.where((f) => f.include).length;
    final error = q.jobs.where((j) => j.status == 'error').firstOrNull;
    return Screen(
      bottom: q.found.isEmpty
          ? null
          : ActionBar(
              children: [
                Expanded(
                  child: Btn(
                    q.busy ? 'Still working…' : (n == 0 ? 'Tap a cutout to add it' : 'Add ${plural(n, 'item')} to closet'),
                    block: true,
                    onTap: n == 0 || q.busy
                        ? null
                        : () async {
                            final store = context.storeRead;
                            final first = store.items.where((i) => i.image != null).isEmpty;
                            final k = await q.save(store, 'photo');
                            q.clear();
                            if (!context.mounted) return;
                            if (first) {
                              Navigator.of(context).pushReplacement(
                                PageRouteBuilder(
                                  pageBuilder: (_, a, _) => FadeTransition(opacity: a, child: const ClosetReady()),
                                  transitionDuration: const Duration(milliseconds: 350),
                                ),
                              );
                            } else {
                              context.toast('${plural(k, 'item')} added to your closet');
                              Navigator.pop(context);
                            }
                          },
                  ),
                ),
              ],
            ),
      children: [
        Row(
          children: [
            const BackBtn(label: 'Back to closet'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Add from photos', style: T.h2),
                  Text(q.jobs.isNotEmpty ? '${plural(q.jobs.length, 'photo')} selected' : 'Every piece in them is cut out for you', style: T.smallMuted),
                ],
              ),
            ),
          ],
        ),
        if (q.jobs.isNotEmpty)
          SizedBox(
            height: 108,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final j in q.jobs) ...[_Thumb(j), const SizedBox(width: 10)],
                Semantics(
                  button: true,
                  label: 'Add photos',
                  child: GestureDetector(
                    onTap: _add,
                    child: Container(
                      width: 84,
                      height: 108,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: T.borderStrong, width: 1.5),
                      ),
                      child: Icon(I.plus, color: T.muted, size: 26),
                    ),
                  ),
                ),
              ],
            ),
          ),
        const Banner2('Cut out on your phone — your photos never leave it', icon: I.lock),
        if (working != null) ScanningCard(job: working),
        if (error != null)
          Banner2(
            error.message ?? 'Failed',
            tone: Tone.warn,
            trailing: q.busy ? null : Btn('Try again', kind: BtnKind.link, onTap: q.retryFailed),
          ),
        if (!q.busy && q.jobs.any((j) => j.status == 'done' && j.pieces == 0))
          Banner2(
            'No clothes found in ${plural(q.jobs.where((j) => j.status == 'done' && j.pieces == 0).length, 'photo')} — '
            'it works best with one person and the whole outfit in frame.',
            tone: Tone.warn,
          ),
        if (q.jobs.isEmpty) ...[
          FCard(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Photos that work best', style: T.h3),
                const SizedBox(height: 6),
                for (final (icon, title, sub) in const [
                  (Icons.accessibility_new_rounded, 'Outfit photos and mirror selfies', 'Every piece you have on becomes its own item'),
                  (Icons.dry_cleaning_outlined, 'Clothes laid flat or on a hanger', 'Whole piece in frame, on a plain background'),
                  (Icons.storefront_outlined, 'Screenshots from a store', 'Product shots cut out cleanly'),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: T.accentSoft, borderRadius: BorderRadius.circular(12)),
                          child: Icon(icon, color: T.accent, size: 21),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              Text(sub, style: T.smallMuted),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Btn('Choose photos', block: true, icon: I.photo, onTap: _add),
        ],
        if (q.found.isNotEmpty) ...[
          Row(
            children: [
              Text('Found ${plural(q.found.length, 'piece')}', style: T.h3),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Tap a cutout to leave it out', style: T.smallMuted, textAlign: TextAlign.end, maxLines: 2),
              ),
            ],
          ),
          for (final (k, f) in q.found.indexed)
            FadeIn(
              key: ValueKey(f.key),
              index: k,
              child: FoundCard(
                f: f,
                onChanged: () {
                  q.persist();
                  setState(() {});
                },
              ),
            ),
        ],
      ],
    );
  }
}

/// Camera with a framing guide; falls back to the system camera / gallery when it is unavailable.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  final q = CutoutQueue();
  CameraController? cam;
  bool? camOk;
  bool outfitMode = false;
  final _told = <PhotoJob>{}; // jobs whose failure or empty result was already reported

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    q.addListener(_queueChanged);
    _initCamera();
    _warm();
  }

  void _queueChanged() {
    if (!mounted) return;
    setState(() {});
    // say when a photo failed or had nothing in it (otherwise the camera just comes back)
    for (final j in q.jobs) {
      if (_told.contains(j)) continue;
      if (j.status == 'error') {
        _told.add(j);
        context.toast(j.message ?? 'Could not cut out that photo');
      } else if (j.status == 'done' && j.pieces == 0) {
        _told.add(j);
        context.toast('No clothes found — lay the piece flat and fill the frame');
      }
    }
  }

  /// The camera has to be let go when the app goes to the background and opened again after.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = cam;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (c != null) {
        setState(() => cam = null);
        c.dispose();
      }
    } else if (state == AppLifecycleState.resumed && cam == null && camOk != false) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw Exception('no camera');
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        cam = c;
        camOk = true;
      });
    } catch (_) {
      if (mounted) setState(() => camOk = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cam?.dispose();
    q.dispose();
    super.dispose();
  }

  Future<void> _shoot() async {
    final c = cam;
    if (c == null || !c.value.isInitialized) {
      final photos = await _pick(context, camera: true);
      if (photos.isNotEmpty) q.add(photos);
      return;
    }
    try {
      final f = await c.takePicture();
      q.add([await f.readAsBytes()]);
    } catch (e) {
      if (mounted) context.toast('Could not take the photo');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (q.found.isNotEmpty || q.working != null) {
      final n = q.found.where((f) => f.include).length;
      final working = q.working;
      return Screen(
        bottom: ActionBar(
          children: [
            Btn('Retake', kind: BtnKind.ghost, onTap: working != null ? null : () => setState(() => q.found.clear())),
            Expanded(
              child: Btn(
                working != null ? 'Still working…' : (n == 0 ? 'Tap a cutout to add it' : 'Add $n to closet'),
                block: true,
                onTap: n == 0 || working != null
                    ? null
                    : () async {
                        final k = await q.save(context.storeRead, 'scan');
                        if (!context.mounted) return;
                        context.toast('${plural(k, 'item')} added');
                        Navigator.pop(context);
                      },
              ),
            ),
          ],
        ),
        children: [
          Row(
            children: [
              Expanded(child: Text('New items', style: T.h2)),
              Btn('Close', kind: BtnKind.link, onTap: () => Navigator.pop(context)),
            ],
          ),
          if (working != null) ScanningCard(job: working),
          for (final (k, f) in q.found.indexed)
            FadeIn(
              key: ValueKey(f.key),
              index: k,
              child: FoundCard(f: f, onChanged: () => setState(() {})),
            ),
        ],
      );
    }
    final pad = MediaQuery.of(context).padding;
    return Scaffold(
      backgroundColor: T.inverse,
      body: Stack(
        children: [
          Positioned.fill(
            child: cam != null && cam!.value.isInitialized
                ? FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(width: cam!.value.previewSize?.height ?? 1080, height: cam!.value.previewSize?.width ?? 1920, child: CameraPreview(cam!)),
                  )
                : const SizedBox(),
          ),
          Positioned(
            left: 20,
            right: 20,
            top: pad.top + 16,
            child: Row(
              children: [
                IconBtn(I.close, label: 'Close camera', bg: const Color(0x73000000), fg: Colors.white, onTap: () => Navigator.pop(context)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(99)),
                  child: Row(
                    children: [
                      for (final (m, label) in [(false, 'Single item'), (true, 'Outfit photo')])
                        Pressable(
                          selected: outfitMode == m,
                          onTap: () => setState(() => outfitMode = m),
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: outfitMode == m ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                            child: Text(
                              label,
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: outfitMode == m ? T.ink : Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Spacer(),
                const SizedBox(width: 44),
              ],
            ),
          ),
          // framing corners
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, c) {
                final l = c.maxWidth * 0.13, t = c.maxHeight * 0.22, b = c.maxHeight * 0.34;
                return Stack(
                  children: [
                    for (final (x, y) in [(0, 0), (1, 0), (0, 1), (1, 1)])
                      Positioned(
                        left: x == 0 ? l : null,
                        right: x == 1 ? l : null,
                        top: y == 0 ? t : null,
                        bottom: y == 1 ? b : null,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            border: Border(
                              left: x == 0 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                              right: x == 1 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                              top: y == 0 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                              bottom: y == 1 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 230 + pad.bottom,
            child: Text(
              camOk == false
                  ? 'Camera not available — tap the shutter to use the system camera'
                  : (outfitMode ? 'Stand back so the whole outfit is in view' : 'Lay it flat on a plain surface and fill the frame'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              height: 200 + pad.bottom,
              color: T.inverse,
              padding: EdgeInsets.fromLTRB(44, 0, 44, pad.bottom + 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    button: true,
                    label: 'Choose from photos',
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pushReplacementNamed('/import'),
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: const Color(0xFF2A2A30),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(I.photo, color: Colors.white),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Take photo',
                    child: GestureDetector(
                      onTap: _shoot,
                      child: Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4),
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 62,
                          height: 62,
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 52),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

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
  it.arriving = false;
  store.putItems([it]);
  if (context.mounted) context.toast('Photo added — ${it.name} now has a real cutout');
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

/// The photo being cut out, with a scan line sweeping over it and the current step.
class ScanningCard extends StatefulWidget {
  final PhotoJob job;
  const ScanningCard({super.key, required this.job});
  @override
  State<ScanningCard> createState() => _ScanningCardState();
}

class _ScanningCardState extends State<ScanningCard> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.job;
    return FCard(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 96,
              height: 124,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (j.bytes != null) Image.memory(j.bytes!, fit: BoxFit.cover, cacheWidth: 240, gaplessPlayback: true),
                  Container(color: const Color(0x334F3BF0)),
                  AnimatedBuilder(
                    animation: c,
                    builder: (context, _) => Align(
                      alignment: Alignment(0, -1 + 2 * Curves.easeInOut.transform(c.value)),
                      child: Container(
                        height: 3,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          boxShadow: [BoxShadow(color: Color(0xCC8B7BFF), blurRadius: 12, spreadRadius: 2)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text('${j.stage}…', key: ValueKey(j.stage), style: T.b14),
                ),
                const SizedBox(height: 10),
                TweenAnimationBuilder<double>(
                  tween: Tween(end: j.fraction),
                  duration: const Duration(milliseconds: 400),
                  builder: (context, v, _) => ProgressBar(v),
                ),
                const SizedBox(height: 8),
                Text('${(j.fraction * 100).round()}% · on your phone, nothing uploaded', style: T.tinyMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown once, after the very first photos: what was found, and the way into outfits.
class ClosetReady extends StatelessWidget {
  const ClosetReady({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final cut = s.itemsNewestFirst.where((i) => i.image != null).toList();
    final outfits = generate(s.available, s.outfitContext).length;
    return Scaffold(
      backgroundColor: T.inverse,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              SizedBox(
                height: 230,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final (k, it) in cut.take(4).indexed)
                      FadeIn(
                        index: k * 2,
                        dy: 30,
                        child: Transform.translate(
                          offset: Offset((k - (cut.take(4).length - 1) / 2) * 62, k.isEven ? -8 : 10),
                          child: Transform.rotate(
                            angle: (k.isEven ? -1 : 1) * 0.07,
                            child: Tile(
                              width: 120,
                              height: 150,
                              radius: 24,
                              color: tileBg(it),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: ItemArt(item: it, size: 96),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              FadeIn(
                index: 6,
                child: Text(
                  'Your closet is ready',
                  textAlign: TextAlign.center,
                  style: T.d(30, color: Colors.white),
                ),
              ),
              const SizedBox(height: 10),
              FadeIn(
                index: 7,
                child: Text(
                  outfits > 0
                      ? '${plural(cut.length, 'piece')} cut out — that makes ${plural(outfits, 'outfit')} already.'
                      : '${plural(cut.length, 'piece')} cut out. Add a top and a bottom (or a dress) and outfits appear.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: T.onDark, fontSize: 15, height: 1.45),
                ),
              ),
              const Spacer(),
              Btn(
                outfits > 0 ? 'See my outfits' : 'Go to my closet',
                kind: BtnKind.accent,
                block: true,
                onTap: () => openTab(context, outfits > 0 ? 1 : 0, view: 0),
              ),
              const SizedBox(height: 6),
              Btn('Add more photos', kind: BtnKind.link, color: T.onDark, onTap: () => Navigator.of(context).pushReplacementNamed('/import')),
            ],
          ),
        ),
      ),
    );
  }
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

/// On the Closet: photos still being cut out, or pieces waiting to be reviewed.
class ImportBanner extends StatelessWidget {
  const ImportBanner({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: importQueue,
      builder: (context, _) {
        final q = importQueue;
        final w = q.working;
        final waiting = q.jobs.where((j) => j.status == 'waiting').length;
        if (w == null && q.found.isEmpty) return const SizedBox.shrink();
        final text = w != null
            ? 'Cutting out ${plural(waiting + 1, 'photo')}… ${(w.fraction * 100).round()}%'
            : '${plural(q.found.length, 'piece')} ready to review';
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: FCard(
            color: T.accentSoft,
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: () => context.go('/import'),
            child: Row(
              children: [
                if (w != null) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)) else Icon(I.check, color: T.accentInk),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T.accentInk),
                  ),
                ),
                Icon(I.chevron, color: T.accentText),
              ],
            ),
          ),
        );
      },
    );
  }
}
