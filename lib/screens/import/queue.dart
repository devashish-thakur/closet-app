part of '../import.dart';

// The cutout queue: photos in, garments out for review (kept across screens and restarts).

const _labelToCat = {'upper': Category.top, 'lower': Category.bottom, 'full': Category.dress, 'item': Category.accessory};
const _defaultStyle = {
  Category.top: 'tee',
  Category.bottom: 'trousers',
  Category.dress: 'dress',
  Category.outer: 'jacket',
  Category.shoes: 'sneakers',
  // (an accessory's kind is left for the person to pick: a bag, belt, hat and scarf are tried on
  // in different places)
};

/// "Navy top", or "Black & beige print bottoms" for a patterned piece.
String defaultName(Category cat, List<String> colours, {bool patterned = false, String? style}) {
  final c = patterned && colours.length > 1 ? '${colours[0]} & ${colours[1].toLowerCase()} print' : (colours.isEmpty ? null : colours.first);
  if (cat == Category.top && style == 'long sleeve') {
    final s = '${c ?? ''} long-sleeve top'.trim();
    return s[0].toUpperCase() + s.substring(1);
  }
  if ((cat == Category.bottom || cat == Category.accessory) && style != null) {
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

  /// A style the person gave it while reviewing (a top marked strapless); else the cutout's own.
  String? style;
  Found(this.key, this.g, this.category, this.name);

  /// Why it cannot be tried on as what it now is (see straight.dart); null when it can. (The
  /// style the person gave is a top's: it counts only while it is one.)
  String? get notStraight => straightIssueFor(g.straightIssues, category, category == Category.top ? (style ?? g.style) : g.style);

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': g.label,
    'w': g.w,
    'h': g.h,
    'colours': g.colours.map((c) => c.toJson()).toList(),
    'notes': g.notes,
    'patterned': g.patterned,
    'style': g.style,
    if (g.straightIssues.isNotEmpty) 'straight': g.straightIssues,
    'joints': ?g.joints,
    'include': include,
    'category': category.name,
    'name': name,
    'png': pngKey,
    'src': srcKey,
    'styleSet': ?style,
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
        joints: m['joints'] is List ? [for (final e in m['joints'] as List) (e as num).toDouble()] : null,
        straightIssues: m['straight'] is Map ? keptIssues({for (final e in (m['straight'] as Map).entries) '${e.key}': '${e.value}'}) : const {},
      );
      found.add(
        Found(m['key'] as String, g, categoryFrom(m['category'] as String), m['name'] as String)
          ..include = m['include'] as bool? ?? true
          ..pngKey = m['png'] as String
          ..srcKey = m['src'] as String
          ..style = m['styleSet'] as String?,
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
          style: (f.category == Category.top ? f.style : null) ?? (f.category == _labelToCat[f.g.label] ? (f.g.style ?? _defaultStyle[f.category]) : _defaultStyle[f.category]),
          colours: f.g.colours,
          warmth: f.category == Category.outer ? 2 : 1,
          image: png,
          srcCrop: src,
          imageW: f.g.w,
          imageH: f.g.h,
          source: source,
          notes: f.g.notes,
          patterned: f.g.patterned,
          joints: f.g.joints,
          straightIssues: f.g.straightIssues.isEmpty ? null : f.g.straightIssues,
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

/// How much of a piece was hidden (behind a hand or arm) and filled in, as a share of it.
double hiddenShare(List<String> notes) {
  for (final n in notes) {
    final m = RegExp(r'reconstructed ([\d.]+)%').firstMatch(n);
    if (m != null) return (double.tryParse(m.group(1)!) ?? 0) / 100;
  }
  return 0;
}

/// What would make a better photo of this piece, when its cutout had to guess a lot; null when
/// the photo was fine.
String? cutoutTip(List<String> notes) {
  if (notes.any((n) => n.startsWith('partly outside the photo'))) return 'Part of it is outside the photo — a photo with the whole piece in it will look better.';
  if (hiddenShare(notes) >= 0.08) return 'A hand or arm covered part of it — a photo with your arms at your sides, or laid flat, will look better.';
  return null;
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
