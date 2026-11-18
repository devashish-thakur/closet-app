// Where a person's joints are in a photo, found on the phone.
//
// One small network (ONNX Runtime, like the cutout models) looks at a square of the photo and
// returns body points. The first look takes the whole photo; each next look centres on the body
// the last one found, until that square stops moving. Nothing leaves the device.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import '../engine/imageops.dart';
import 'fit.dart';

class BodyPose {
  final List<V2> joints; // the twelve fit joints, in photo pixels
  final List<double> seen; // 0..1: how sure each joint is visible and in the picture
  final double score; // 0..1: is there a person at all
  final int w, h; // the photo the joints refer to

  /// Where to look first in the next frame of a video (centre x, centre y, side), if anywhere.
  final (double, double, double)? next;

  /// The head: nose, the person's left ear, right ear, left eye, right eye (photo pixels).
  final List<V2> head;

  /// The hands: the person's left pinky, index and thumb, then the right ones (photo pixels; the
  /// network's rough points round the knuckles).
  final List<V2> hands;
  BodyPose(this.joints, this.seen, this.score, this.w, this.h, {this.next, this.head = const [], this.hands = const []});

  Map<String, dynamic> toJson() => {'joints': jointsToList(joints), 'seen': seen, 'score': score, 'w': w, 'h': h};
  static BodyPose? fromJson(Object? j) {
    if (j is! Map || j['joints'] is! List || (j['joints'] as List).length != jointCount * 2) return null;
    return BodyPose(
      jointsFromList((j['joints'] as List).cast<num>()),
      [for (final v in (j['seen'] as List?) ?? List.filled(jointCount, 1.0)) (v as num).toDouble()],
      (j['score'] as num?)?.toDouble() ?? 1,
      (j['w'] as num).toInt(),
      (j['h'] as num).toInt(),
    );
  }
}

/// The network: 256x256 RGB (0..1, row by row) in; 39 points x (x, y, z, visibility, presence)
/// in input pixels and a person score out.
typedef PoseNet = Future<(Float32List, double)> Function(Float32List input);

const _size = 256;
// the network's points that are the fit's twelve joints (shoulders, elbows, wrists, hips, knees, ankles)
const _fitJoints = [11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28];

/// The square (centre [cx],[cy], side [side]) of the photo as network input; black outside it.
Float32List poseCrop(RGBImage img, double cx, double cy, double side) {
  final out = Float32List(_size * _size * 3);
  final k = side / _size;
  final w = img.w, h = img.h, rgb = img.rgb;
  var o = 0;
  for (var j = 0; j < _size; j++) {
    final sy = cy + (j - _size / 2) * k;
    final y0 = sy.floor(), fy = sy - y0;
    for (var i = 0; i < _size; i++, o += 3) {
      final sx = cx + (i - _size / 2) * k;
      final x0 = sx.floor(), fx = sx - x0;
      if (x0 < -1 || y0 < -1 || x0 >= w || y0 >= h) continue;
      for (var c = 0; c < 3; c++) {
        double px(int x, int y) => x < 0 || y < 0 || x >= w || y >= h ? 0.0 : rgb[(y * w + x) * 3 + c].toDouble();
        final top = px(x0, y0) * (1 - fx) + px(x0 + 1, y0) * fx;
        final bot = px(x0, y0 + 1) * (1 - fx) + px(x0 + 1, y0 + 1) * fx;
        out[o + c] = (top * (1 - fy) + bot * fy) / 255;
      }
    }
  }
  return out;
}

double _sigmoid(double v) => 1 / (1 + math.exp(-v));

/// Find the body in [img]. Null when the network sees no person.
///
/// For video, [start] is where the last frame's person was (its [BodyPose.next]); with it, one or
/// two looks are enough.
Future<BodyPose?> estimatePose(RGBImage img, PoseNet net, {int passes = 8, (double, double, double)? start}) async {
  var cx = img.w / 2, cy = img.h / 2, side = math.max(img.w, img.h).toDouble();
  if (start != null && start.$3 > 8) {
    (cx, cy, side) = start;
  }
  (double, double, double)? next;
  Float32List? lm;
  var score = 0.0;
  for (var i = 0; i < passes; i++) {
    final (out, sc) = await net(poseCrop(img, cx, cy, side));
    if (out.length < 35 * 5) return null;
    final k = side / _size;
    // to photo pixels
    final at = Float32List.fromList(out);
    for (var p = 0; p * 5 < at.length; p++) {
      at[p * 5] = (at[p * 5] - _size / 2) * k + cx;
      at[p * 5 + 1] = (at[p * 5 + 1] - _size / 2) * k + cy;
    }
    lm = at;
    score = sc;
    // the network's own rule for where to look next: centre on its hips point (33) and reach to
    // its scale point (34), plus a quarter
    final hx = at[33 * 5], hy = at[33 * 5 + 1];
    final r = math.sqrt(math.pow(at[34 * 5] - hx, 2) + math.pow(at[34 * 5 + 1] - hy, 2));
    if (!r.isFinite || r < 4) {
      next = null;
      break;
    }
    final ns = 2 * r * 1.25;
    next = (hx, hy, ns);
    final settled = (hx - cx).abs() + (hy - cy).abs() + (ns - side).abs() < 0.03 * side;
    cx = hx;
    cy = hy;
    side = ns;
    if (settled && i > 0) break;
  }
  if (lm == null || score < 0.3) return null;
  final found = lm;
  return BodyPose(
    [for (final j in _fitJoints) V2(found[j * 5], found[j * 5 + 1])],
    [for (final j in _fitJoints) math.min(_sigmoid(found[j * 5 + 3]), _sigmoid(found[j * 5 + 4]))],
    score,
    img.w,
    img.h,
    next: next,
    head: [for (final k in _headPoints) V2(found[k * 5], found[k * 5 + 1])],
    hands: [for (final k in _handPoints) V2(found[k * 5], found[k * 5 + 1])],
  );
}

// the network's points for the nose, left ear, right ear, left eye, right eye
const _headPoints = [0, 7, 8, 2, 5];
// and for the left pinky, index, thumb, then the right ones
const _handPoints = [17, 19, 21, 18, 20, 22];

/// What stops a photo from working as a try-on photo, in words for the person; null when it is fine.
/// The try-on takes one pose only, the one garments are fitted for: the whole body, facing the
/// camera, standing straight with the weight on both feet, arms straight and a little away from
/// the sides, legs straight with the feet a little apart.
String? tryOnPoseProblem(BodyPose? p) {
  if (p == null) return 'No one found in the photo — stand where the camera sees all of you';
  final j = p.joints;
  bool inside(V2 v, [double m = 0.01]) => v.x > p.w * m && v.x < p.w * (1 - m) && v.y > p.h * m && v.y < p.h * (1 - m);
  if (!inside(j[jLA]) || !inside(j[jRA]) || p.seen[jLA] < 0.35 && p.seen[jRA] < 0.35) return 'Step back until your feet are in the picture';
  if (!inside(j[jLS]) || !inside(j[jRS]) || j[jLS].y < p.h * 0.1) return 'Step back until your head and shoulders are in the picture';
  final f = BodyFrame(j);
  final sh = (j[jLS] - j[jRS]).len;
  if (f.torso < p.h * 0.12) return 'Come a little closer — you are small in the picture';
  if (sh < 0.42 * f.torso) return 'Turn to face the camera';
  if (j[jLS].x < j[jRS].x) return 'Turn to face the camera';
  if ((j[jLS].y - j[jRS].y).abs() > 0.22 * sh) return 'Stand up straight';
  if (j[jLK].y < j[jLH].y + 0.5 * f.torso || j[jRK].y < j[jRH].y + 0.5 * f.torso) return 'Stand up straight, legs under you';
  // the one pose every garment is made for: upright, level, arms straight and a little out,
  // legs straight under the hips, feet a little apart
  // (measured against the body itself, not the picture: a phone held a little tilted is fine,
  // and the hips' points are not exact)
  final ms = (j[jLS] + j[jRS]) / 2, mh = (j[jLH] + j[jRH]) / 2, ma = (j[jLA] + j[jRA]) / 2;
  if (_bend(ma, mh, ms) > 12) return 'Stand up straight, not leaning';
  // weight on one leg tips the hips against the shoulders (a tilted phone tips both alike); the
  // hips' points are rough, so only a clear tip counts (standing evenly measured up to about 11°)
  final level = math.atan2(j[jLS].y - j[jRS].y, j[jLS].x - j[jRS].x);
  final hipsTilt = math.atan2(j[jLH].y - j[jRH].y, j[jLH].x - j[jRH].x) - level;
  if (math.asin(math.sin(hipsTilt).abs()) * 180 / math.pi > 15) return 'Stand with your weight on both feet';
  // arms: hands away from the body's middle (not folded, not in pockets) and below the shoulders
  if (j[jLW].y < j[jLS].y || j[jRW].y < j[jRS].y) return 'Lower your arms';
  final leftOut = j[jLW].x - j[jLH].x, rightOut = j[jRH].x - j[jRW].x;
  if (leftOut < 0.04 * sh || rightOut < 0.04 * sh) return 'Hold your arms a little away from your sides';
  for (final (s, e, w) in const [(jLS, jLE, jLW), (jRS, jRE, jRW)]) {
    if (_bend(j[s], j[e], j[w]) > 35) return 'Keep your arms straight, hanging down';
    if (_fromVertical(j[w] - j[s]) > 40) return 'Lower your arms — just a little away from your sides';
  }
  for (final (h, k, a) in const [(jLH, jLK, jLA), (jRH, jRK, jRA)]) {
    if (_bend(j[h], j[k], j[a]) > 20 || _fromVertical(j[a] - j[h]) > 15) return 'Stand with your legs straight, under your hips';
  }
  final hipW = (j[jLH] - j[jRH]).len, feet = j[jLA].x - j[jRA].x;
  if (feet < 0.5 * hipW) return 'Stand with your feet a little apart';
  if (feet > 2 * hipW) return 'Bring your feet in, under your hips';
  return null;
}

/// The try-on pose, in words for the person.
const tryOnPoseSteps =
    'The try-on takes one pose: the whole of you in the picture, head to feet, facing the camera; standing straight, weight on both feet; '
    'arms straight and a little away from your sides; legs straight, feet a little apart.';

/// How far a limb bends at its middle joint, in degrees (0 when straight).
double _bend(V2 a, V2 b, V2 c) {
  final u = b - a, v = c - b;
  final cos = (u.x * v.x + u.y * v.y) / math.max(1e-6, u.len * v.len);
  return math.acos(cos.clamp(-1.0, 1.0)) * 180 / math.pi;
}

/// How far a direction leans from straight down, in degrees.
double _fromVertical(V2 d) => math.atan2(d.x.abs(), d.y) * 180 / math.pi;

/// The part of a photo that holds the person (head to feet, with some room), as left, top,
/// width, height: a try-on photo is kept cropped to this, so the person fills the picture.
(int, int, int, int) bodyBox(int w, int h, List<V2> j) {
  final f = BodyFrame(j);
  // (room above the head for a hat)
  var top = math.min(j[jLS].y, j[jRS].y) - 1.15 * f.torso, bottom = math.max(j[jLA].y, j[jRA].y) + 0.25 * f.torso;
  var left = j.map((p) => p.x).reduce(math.min) - 0.7 * f.shW, right = j.map((p) => p.x).reduce(math.max) + 0.7 * f.shW;
  // not narrower than half its height (a phone-shaped picture)
  final need = 0.5 * (bottom - top) - (right - left);
  if (need > 0) {
    left -= need / 2;
    right += need / 2;
  }
  final x0 = left.floor().clamp(0, w - 1), y0 = top.floor().clamp(0, h - 1);
  final x1 = right.ceil().clamp(x0 + 1, w), y1 = bottom.ceil().clamp(y0 + 1, h);
  return (x0, y0, x1 - x0, y1 - y0);
}

/// The pose network, loaded when first needed and let go a while after the last photo.
class PoseEngine {
  PoseEngine._();
  static final PoseEngine instance = PoseEngine._();
  static const asset = 'assets/models/pose.onnx';

  OrtSession? _session;
  Future<void>? _loading;
  Timer? _idle;

  Future<void> _load() async {
    final ort = OnnxRuntime();
    final opts = kIsWeb ? OrtSessionOptions() : OrtSessionOptions(intraOpNumThreads: 2);
    _session ??= kIsWeb ? await ort.createSession('assets/$asset', options: opts) : await ort.createSessionFromAsset(asset, options: opts);
  }

  Future<void> warmUp() {
    _idle?.cancel();
    return _loading ??= _load().catchError((Object e) {
      _loading = null;
      throw e;
    });
  }

  Future<void> release() async {
    final s = _session;
    _session = null;
    _loading = null;
    await s?.close();
  }

  Future<(Float32List, double)> _run(Float32List input) async {
    final s = _session!;
    final v = await OrtValue.fromList(input, [1, _size, _size, 3]);
    try {
      final out = await s.run({s.inputNames.first: v});
      Float32List? points;
      var score = 0.0;
      for (final t in out.values) {
        final data = await t.asFlattenedList();
        if (data.length == 195) {
          points = data is Float32List ? data : Float32List.fromList([for (final e in data) (e as num).toDouble()]);
        } else if (data.length == 1) {
          score = (data.first as num).toDouble();
        }
        await t.dispose();
      }
      return (points ?? Float32List(0), score);
    } finally {
      await v.dispose();
    }
  }

  /// Joints of the person in [img], or null when there is none.
  Future<BodyPose?> detect(RGBImage img, {int passes = 8, (double, double, double)? start}) async {
    await warmUp();
    try {
      return await estimatePose(img, _run, passes: passes, start: start);
    } finally {
      _idle?.cancel();
      _idle = Timer(const Duration(seconds: 60), () => release().catchError((Object e) => debugPrint('Releasing the pose model failed: $e')));
    }
  }
}

/// The pose finder the screens use (tests swap in a fake).
Future<BodyPose?> Function(RGBImage img) poseFinder = PoseEngine.instance.detect;

/// The pose finder for live video frames (tests swap in a fake).
Future<BodyPose?> Function(RGBImage img, (double, double, double)? start) poseTracker =
    (img, start) => PoseEngine.instance.detect(img, passes: start == null ? 4 : 2, start: start);
