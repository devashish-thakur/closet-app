// Camera frames for the live try-on preview: the raw picture a phone's camera streams (YUV on
// Android, BGRA on iPhone, lying on its side as the sensor sees it) turned into a small upright
// RGB picture. Pure Dart, so it runs in a background isolate and is tested without a phone.
import 'dart:math' as math;
import 'dart:typed_data';

import '../engine/imageops.dart';

class CameraFrame {
  final int width, height; // as delivered
  final String format; // 'yuv420' (three planes) | 'bgra8888' (one plane)
  final List<Uint8List> planes;
  final List<int> rowStride, pixelStride;
  CameraFrame(this.width, this.height, this.format, this.planes, this.rowStride, this.pixelStride);
}

/// [f] turned clockwise by [rotation] degrees (0, 90, 180 or 270) and shrunk (by whole steps) so
/// its longer side is about [maxSide].
RGBImage frameToRgb(CameraFrame f, int rotation, int maxSide) {
  final step = math.max(1, (math.max(f.width, f.height) / maxSide).ceil());
  final sw = f.width ~/ step, sh = f.height ~/ step; // the shrunk frame, before turning
  final turned = rotation == 90 || rotation == 270;
  final ow = turned ? sh : sw, oh = turned ? sw : sh;
  final out = Uint8List(ow * oh * 3);
  final yuv = f.format == 'yuv420';
  final p0 = f.planes[0];
  final r0 = f.rowStride[0];
  final pu = yuv ? f.planes[1] : p0, pv = yuv ? f.planes[2] : p0;
  final ru = yuv ? f.rowStride[1] : 0, su = yuv ? f.pixelStride[1] : 0;
  final rv = yuv ? f.rowStride[2] : 0, sv = yuv ? f.pixelStride[2] : 0;
  final bpp = yuv ? 1 : math.max(4, f.pixelStride[0]);
  var o = 0;
  for (var ny = 0; ny < oh; ny++) {
    for (var nx = 0; nx < ow; nx++, o += 3) {
      // where this output pixel comes from in the shrunk, unturned frame
      int x, y;
      switch (rotation) {
        case 90:
          x = ny;
          y = sh - 1 - nx;
        case 180:
          x = sw - 1 - nx;
          y = sh - 1 - ny;
        case 270:
          x = sw - 1 - ny;
          y = nx;
        default:
          x = nx;
          y = ny;
      }
      final fx = x * step, fy = y * step;
      int r, g, b;
      if (yuv) {
        final yy = p0[fy * r0 + fx].toDouble();
        final ui = (fy >> 1) * ru + (fx >> 1) * su, vi = (fy >> 1) * rv + (fx >> 1) * sv;
        final u = (ui < pu.length ? pu[ui] : 128) - 128.0, v = (vi < pv.length ? pv[vi] : 128) - 128.0;
        r = clamp8(yy + 1.402 * v);
        g = clamp8(yy - 0.344136 * u - 0.714136 * v);
        b = clamp8(yy + 1.772 * u);
      } else {
        final i = fy * r0 + fx * bpp;
        b = p0[i];
        g = p0[i + 1];
        r = p0[i + 2];
      }
      out[o] = r;
      out[o + 1] = g;
      out[o + 2] = b;
    }
  }
  return RGBImage(ow, oh, out);
}

/// Which way to turn a phone's frames to stand them up, best guess first: the sensor's own angle,
/// then the others (tried in turn while no one is found, in case a phone reports it wrong).
List<int> rotationGuesses(int sensorOrientation, {required bool frameIsLandscape, required bool screenIsPortrait}) {
  final first = frameIsLandscape == screenIsPortrait ? sensorOrientation % 360 : 0;
  return [first, (first + 180) % 360, (first + 90) % 360, (first + 270) % 360];
}

/// Joints that do not jump about: each new reading is mixed with the last.
class JointSmoother {
  List<double>? _last;
  final double keep; // share of the last reading kept
  JointSmoother({this.keep = 0.45});

  List<double> add(List<double> joints, {double jump = double.infinity}) {
    final last = _last;
    if (last == null || last.length != joints.length) return _last = [...joints];
    // a big move (stepping into view, a new person): start again rather than drift
    var moved = 0.0;
    for (var i = 0; i < joints.length; i++) {
      moved = math.max(moved, (joints[i] - last[i]).abs());
    }
    if (moved > jump) return _last = [...joints];
    return _last = [for (var i = 0; i < joints.length; i++) last[i] * keep + joints[i] * (1 - keep)];
  }

  void reset() => _last = null;
}
