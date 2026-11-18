// The cutout engine as the app uses it: decodes a photo, runs the two networks with ONNX Runtime
// on the phone, and does all the image work in a background isolate. Nothing leaves the device.
import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as im;

import '../models.dart' show Category;
import '../tryon/compose.dart' show clearWornArms;
import '../tryon/fit.dart' show GarmentMask, jointsFromList;
import '../tryon/pose.dart';
import '../tryon/straight.dart';
import 'colors.dart';
import 'imageops.dart';
import 'pipeline.dart';

class CutoutGarment {
  final String label;
  final Uint8List png; // transparent cutout
  final Uint8List src; // the photo behind it (same crop), JPEG, for the Keep brush
  final int w, h;
  final List<ColourInfo> colours;
  final List<String> notes;
  final bool patterned;
  final String? style; // skirt / shorts / trousers for lower garments, when the shape says so
  final int ox, oy; // where the cutout's corner was in the (working-size) photo

  /// For a garment cut from a photo of someone wearing it: where that person's joints are, in
  /// cutout pixels (x, y pairs; see tryon/fit.dart). The try-on uses them to fit the garment.
  List<double>? joints;

  /// Why it cannot be tried on, for each way it could be worn ('top', 'bottom', 'full'): only
  /// those its photo is not straight for (see tryon/straight.dart).
  final Map<String, String> straightIssues;
  CutoutGarment(
    this.label,
    this.png,
    this.src,
    this.w,
    this.h,
    this.colours,
    this.notes, {
    this.patterned = false,
    this.style,
    this.ox = 0,
    this.oy = 0,
    this.joints,
    this.straightIssues = const {},
  });

  /// Why it cannot be tried on as [c]; null when it can (or is not fitted at all).
  String? notStraightAs(Category c) => straightIssueFor(straightIssues, c, style);
}

class CutoutResult {
  final String mode;
  final bool person;
  final List<CutoutGarment> garments;
  final List<String> skipped;
  final Uint8List thumb;
  final Map<String, int> timings;
  CutoutResult(this.mode, this.person, this.garments, this.skipped, this.thumb, this.timings);
}

typedef EngineProgress = void Function(String stage, double fraction);

/// Heavy pure-Dart work goes to a background isolate (web has none, so it runs inline there).
/// Each step is a top-level function taking only plain data, so nothing from the UI (callbacks,
/// widgets, notifiers) is ever captured and sent to the isolate.
Future<R> _bg<R>(R Function() f) => kIsWeb ? Future<R>(f) : Isolate.run(f);

Future<Float32List> chwInBackground(RGBImage img, int size, bool cloth) => _bg(() => toCHW(img, size, cloth));
Future<List<Float32List>> parseInBackground(Float32List logits, int w, int h) => _bg(() => parsePlanes(logits, w, h));
Future<Float32List> saliencyInBackground(Float32List y, int w, int h) => _bg(() => saliencyPlane(y, w, h));
Future<List<List<int>>> zoomInBackground(RGBImage img, List<Float32List> P, Float32List F) => _bg(() => zoomCrops(img, P, F));

/// Post-processing and encoding in the background, with stage updates streamed back to [progress].
/// [joints]: where the person's joints are in the photo (x, y pairs), when someone is wearing the
/// clothes: arms and hands that came with a garment are then taken out of it.
Future<CutoutResult> finishInBackground(RGBImage img, List<Float32List> P, Float32List F, EngineProgress progress, [List<double>? joints]) async {
  if (kIsWeb) return _finish(img, P, F, progress, joints);
  final port = ReceivePort();
  port.listen((m) {
    if (m is List && m.length == 2) progress(m[0] as String, (m[1] as num).toDouble());
  });
  try {
    return await _finishIsolate(img, P, F, port.sendPort, joints);
  } finally {
    port.close();
  }
}

Future<CutoutResult> _finishIsolate(RGBImage img, List<Float32List> P, Float32List F, SendPort send, List<double>? joints) =>
    Isolate.run(() => _finish(img, P, F, (s, f) => send.send([s, f]), joints));

class CutoutEngine {
  CutoutEngine._();
  static final CutoutEngine instance = CutoutEngine._();

  static const clothAsset = 'assets/models/cloth.onnx';
  static const personAsset = 'assets/models/person.onnx';

  OrtSession? _cloth, _person;
  Future<void>? _loading;
  bool get ready => _cloth != null && _person != null;

  /// Working resolution: the longest side of the photo is brought to this many pixels.
  int maxSide = 1024;

  Future<void> warmUp() {
    _idle?.cancel();
    final f = _loading ??= _load().catchError((Object e) {
      _loading = null;
      throw e;
    });
    f.then((_) => _releaseLater(), onError: (_) {});
    return f;
  }

  // The models take a lot of memory: let them go a while after the last photo, and load them
  // again (a few seconds) the next time one comes in.
  Timer? _idle;
  int _busy = 0;
  static const idleRelease = Duration(seconds: 90);

  void _releaseLater() {
    _idle?.cancel();
    _idle = Timer(idleRelease, () => release().catchError((Object e) => debugPrint('Releasing the models failed: $e')));
  }

  /// Free the models now (unless a photo is being cut out).
  Future<void> release() async {
    _idle?.cancel();
    if (_busy > 0) return; // busy: released after the last photo instead
    if (!ready && _loading != null) {
      // still loading (or a load that went wrong is settling): try again later
      _releaseLater();
      return;
    }
    // detach first (no await before this), so a photo arriving now loads fresh models;
    // a half-loaded pair (one model failed) is let go too
    final c = _cloth, p = _person;
    _cloth = null;
    _person = null;
    _loading = null;
    try {
      await c?.close();
    } finally {
      await p?.close();
    }
  }

  Future<void> _load() async {
    final ort = OnnxRuntime();
    // 4 threads suits phones (big cores); the web runtime picks its own thread count
    final opts = kIsWeb ? OrtSessionOptions() : OrtSessionOptions(intraOpNumThreads: 4);
    if (kIsWeb) {
      // the web plugin fetches the model by URL; Flutter serves assets under assets/
      _cloth ??= await ort.createSession('assets/$clothAsset', options: opts);
      _person ??= await ort.createSession('assets/$personAsset', options: opts);
    } else {
      _cloth ??= await ort.createSessionFromAsset(clothAsset, options: opts);
      _person ??= await ort.createSessionFromAsset(personAsset, options: opts);
    }
  }

  Future<Float32List> _run(OrtSession s, Float32List x, List<int> shape) async {
    final v = await OrtValue.fromList(x, shape);
    try {
      final out = await s.run({s.inputNames.first: v});
      final o = out[s.outputNames.first] ?? out.values.first;
      final data = await o.asFlattenedList();
      for (final t in out.values) {
        await t.dispose();
      }
      if (data is Float32List) return data;
      return Float32List.fromList(data.map((e) => (e as num).toDouble()).toList());
    } finally {
      await v.dispose();
    }
  }

  /// Where the person's own clothes are in a try-on photo (see [clothesMapOf]); runs both
  /// networks once, without the zoomed second look.
  Future<Uint8List> clothesMap(RGBImage img, {EngineProgress? onProgress}) async {
    _busy++;
    _idle?.cancel();
    try {
      final p = onProgress ?? (_, _) {};
      await warmUp();
      final w = img.w, h = img.h;
      p('Finding your clothes', 0.1);
      final x1 = await chwInBackground(img, 768, true);
      final logits = await _run(_cloth!, x1, [1, 3, 768, 768]);
      final P = await parseInBackground(logits, w, h);
      p('Finding you', 0.45);
      final x2 = await chwInBackground(img, 1024, false);
      final sal = await _run(_person!, x2, [1, 3, 1024, 1024]);
      final F = await saliencyInBackground(sal, w, h);
      p('Almost ready', 0.75);
      return await _bg(() => clothesMapOf(postProcess(img, P, F), F));
    } finally {
      _busy--;
      if (_busy == 0) _releaseLater();
    }
  }

  /// Cut every garment out of one photo (JPEG/PNG/HEIC bytes as the picker returns them).
  Future<CutoutResult> process(Uint8List bytes, {EngineProgress? onProgress}) async {
    _busy++;
    _idle?.cancel();
    try {
      return await _process(bytes, onProgress: onProgress);
    } finally {
      _busy--;
      if (_busy == 0) _releaseLater();
    }
  }

  Future<CutoutResult> _process(Uint8List bytes, {EngineProgress? onProgress}) async {
    final p = onProgress ?? (_, _) {};
    if (!ready) p('Preparing the models (first time takes a few seconds)', 0.02);
    await warmUp();
    p('Reading the photo', 0.04);
    final img = await decodeForEngine(bytes, maxSide);
    final w = img.w, h = img.h;
    final timings = <String, int>{};
    final sw = Stopwatch()..start();
    void lap(String k) {
      timings[k] = sw.elapsedMilliseconds;
      sw.reset();
    }

    p('Finding clothes', 0.08);
    final x1 = await chwInBackground(img, 768, true);
    final logits = await _run(_cloth!, x1, [1, 3, 768, 768]);
    final P = await parseInBackground(logits, w, h);
    lap('parse');
    p('Finding the person', 0.35);
    final x2 = await chwInBackground(img, 1024, false);
    final sal = await _run(_person!, x2, [1, 3, 1024, 1024]);
    final F = await saliencyInBackground(sal, w, h);
    lap('saliency');
    final crops = await zoomInBackground(img, P, F);
    if (crops.isNotEmpty) {
      p('Looking closer', 0.5);
      for (final rect in crops) {
        final crop = cropImage(img, rect[0], rect[1], rect[2], rect[3]);
        final xc = await chwInBackground(crop, 768, true);
        final lc = await _run(_cloth!, xc, [1, 3, 768, 768]);
        final pc = await parseInBackground(lc, crop.w, crop.h);
        pasteParse(P, w, rect, pc);
      }
      lap('zoom');
    }
    // someone wearing the clothes: where their joints are (to take arms out of the cutouts, and
    // for the try-on to fit the pieces)
    List<double>? joints;
    if (_hasPerson(F)) {
      try {
        final pose = await poseFinder(img);
        if (pose != null && pose.score >= 0.5) joints = [for (final j in pose.joints) ...[j.x, j.y]];
      } catch (e) {
        debugPrint('Pose not found for this photo: $e');
      }
      lap('pose');
    }
    p('Separating garments', 0.62);
    final out = await finishInBackground(img, P, F, p, joints);
    lap('post');
    out.timings.addAll(timings);
    p('Done', 1);
    return out;
  }
}

/// Where the person's own clothes are, as an RGBA picture the size of the photo: R = top or
/// dress, G = bottoms or dress, B = the person (the try-on covers these with new clothes).
Uint8List clothesMapOf(ExtractResult r, Float32List F) {
  final w = r.w, h = r.h;
  final out = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    out[i * 4 + 2] = clamp8(F[i] * 255);
    out[i * 4 + 3] = 255;
  }
  for (final g in r.garments) {
    if (g.label == 'item' || g.alpha == null || g.bbox == null) continue;
    final b = g.bbox!;
    final bw = b[2] - b[0];
    final top = g.label != 'lower', bottom = g.label != 'upper';
    for (var y = b[1]; y < b[3]; y++) {
      for (var x = b[0]; x < b[2]; x++) {
        final a = clamp8(g.alpha![(y - b[1]) * bw + (x - b[0])] * 255);
        final i = (y * w + x) * 4;
        if (top && a > out[i]) out[i] = a;
        if (bottom && a > out[i + 1]) out[i + 1] = a;
      }
    }
  }
  return out;
}

/// Post-processing + encoding, in the background isolate.
/// Is there a person in the photo at all (enough of the saliency map)?
bool _hasPerson(Float32List F) {
  var n = 0;
  for (var i = 0; i < F.length; i += 7) {
    if (F[i] > 0.5) n++;
  }
  return n * 7 > F.length * 0.03;
}

CutoutResult _finish(RGBImage img, List<Float32List> P, Float32List F, Progress say, [List<double>? joints]) {
  final r = postProcess(img, P, F, const ExtractOptions(), say);
  say('Saving cutouts', 0.95);
  final garments = <CutoutGarment>[];
  for (final g in r.garments) {
    // a person was found, but no clothes the parser could tell apart (a far-off or blurred
    // figure): the whole person is not an item to keep
    if (joints != null && isUnreadPerson(g, joints)) {
      r.skipped.add('a person whose clothes could not be told apart');
      continue;
    }
    final b = g.bbox!;
    final cw = b[2] - b[0], ch = b[3] - b[1];
    final rgba = Uint8List(cw * ch * 4);
    for (var i = 0; i < cw * ch; i++) {
      final a = clamp8(g.alpha![i] * 255);
      if (a > 0) {
        rgba[i * 4] = g.rgb![i * 3];
        rgba[i * 4 + 1] = g.rgb![i * 3 + 1];
        rgba[i * 4 + 2] = g.rgb![i * 3 + 2];
      }
      rgba[i * 4 + 3] = a;
    }
    // the wearer's joints in this cutout; arms and hands that came with a top are taken out
    final local = r.person && joints != null ? [for (var k = 0; k + 1 < joints.length; k += 2) ...[joints[k] - b[0], joints[k + 1] - b[1]]] : null;
    if (local != null && g.label != 'lower') clearWornArms(rgba, cw, ch, jointsFromList(local));
    final png = im.encodePng(im.Image.fromBytes(width: cw, height: ch, bytes: rgba.buffer, numChannels: 4), level: 6);
    // only garments photographed straight can be tried on (for whatever it turns out to be)
    final straight = straightIssues(GarmentMask.fromRgba(cw, ch, rgba), local == null ? null : jointsFromList(local));
    final srcRgb = g.image ?? img.rgb;
    final crop = Uint8List(cw * ch * 3);
    for (var y = 0; y < ch; y++) {
      crop.setRange(y * cw * 3, (y + 1) * cw * 3, srcRgb, ((y + b[1]) * img.w + b[0]) * 3);
    }
    final jpg = im.encodeJpg(im.Image.fromBytes(width: cw, height: ch, bytes: crop.buffer, numChannels: 3), quality: 90);
    final partial = g.notes.contains('partly outside the photo');
    garments.add(
      CutoutGarment(
        g.label,
        png,
        jpg,
        cw,
        ch,
        g.colours,
        g.notes,
        patterned: isPatterned(g.rgb!, g.alpha!, cw, ch),
        ox: b[0],
        oy: b[1],
        joints: local,
        straightIssues: straight,
        style: partial
            ? (g.label == 'full' ? 'dress' : null)
            : switch (g.label) {
                'lower' => lowerStyle(g.alpha!, cw, ch),
                'upper' => upperStyle(g.alpha!, cw, ch),
                'full' => 'dress',
                _ => null,
              },
      ),
    );
  }
  final ts = math.min(1.0, 360 / math.max(img.w, img.h));
  final small = resizeRGB(img, math.max(1, (img.w * ts).round()), math.max(1, (img.h * ts).round()));
  final thumb = im.encodeJpg(im.Image.fromBytes(width: small.w, height: small.h, bytes: small.rgb.buffer, numChannels: 3), quality: 82);
  return CutoutResult(r.mode, r.person, garments, r.skipped, thumb, Map.of(r.timings));
}

/// Decode with the platform codec (applies EXIF rotation), composite on white, shrink to maxSide.
Future<RGBImage> decodeForEngine(Uint8List bytes, int maxSide) async {
  // Decode straight to about twice the working size: a 48 MP photo would otherwise need ~190 MB.
  // Only the longer side is constrained, so the aspect ratio (and EXIF rotation) is kept.
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (iw, ih) {
      final cap = maxSide * 2;
      if (math.max(iw, ih) <= cap) return const ui.TargetImageSize();
      return iw >= ih ? ui.TargetImageSize(width: cap) : ui.TargetImageSize(height: cap);
    },
  );
  final frame = await codec.getNextFrame();
  final src = frame.image;
  final s = math.min(1.0, maxSide / math.max(src.width, src.height));
  final w = math.max(1, (src.width * s).round()), h = math.max(1, (src.height * s).round());
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  final dst = ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  canvas.drawRect(dst, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  canvas.drawImageRect(src, ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()), dst, ui.Paint()..filterQuality = ui.FilterQuality.medium);
  final scaled = await rec.endRecording().toImage(w, h);
  final bd = await scaled.toByteData(format: ui.ImageByteFormat.rawRgba);
  src.dispose();
  scaled.dispose();
  codec.dispose();
  final rgba = bd!.buffer.asUint8List();
  final rgb = Uint8List(w * h * 3);
  for (var i = 0; i < w * h; i++) {
    rgb[i * 3] = rgba[i * 4];
    rgb[i * 3 + 1] = rgba[i * 4 + 1];
    rgb[i * 3 + 2] = rgba[i * 4 + 2];
  }
  return RGBImage(w, h, rgb);
}
