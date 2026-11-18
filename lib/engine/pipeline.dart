// Garment cutout pipeline - on-device port of clothcut.py (without the Segment Anything stage,
// which is too large for phones). Pure functions over typed lists; the two neural networks run
// elsewhere (engine.dart), so this file runs in a background isolate and in plain Dart tests.
import 'dart:math' as math;
import 'dart:typed_data';

import 'colors.dart';
import 'imageops.dart';

const Map<int, String> classNames = {1: 'upper', 2: 'lower', 3: 'full'};

class Garment {
  String label; // upper | lower | full | item
  Mask mask;
  final double score;
  final int subject;
  final bool person;
  final List<String> notes;
  Uint8List? image; // source with synthesised (occluded) parts, rgb
  Mask? never; // certain backdrop / shadow
  Float32List? alpha;
  Uint8List? rgb;
  List<int>? bbox; // x0, y0, x1, y1 (exclusive)
  List<ColourInfo> colours = [];
  Garment({required this.label, required this.mask, required this.score, required this.subject, required this.person, required this.notes, this.never});
}

class ExtractResult {
  final int w, h;
  final String mode; // worn | product | none
  final bool person;
  final List<Garment> garments;
  final List<String> skipped;
  final Map<String, int> timings;
  final Map<String, Object> debug;
  ExtractResult(this.w, this.h, this.mode, this.person, this.garments, this.skipped, this.timings, this.debug);
}

double _hyp(double a, double b) => math.sqrt(a * a + b * b);
double _hyp3(double a, double b, double c) => math.sqrt(a * a + b * b + c * c);

// ============================================================== model stages (pre/post)
/// NCHW float32 input for the parser (768, ImageNet-normalised) or IS-Net (1024, x/255-0.5).
Float32List toCHW(RGBImage img, int size, bool cloth) {
  final r = resizeRGB(img, size, size);
  final n = size * size;
  final out = Float32List(3 * n);
  const mean = [0.485, 0.456, 0.406], std = [0.229, 0.224, 0.225];
  for (var i = 0; i < n; i++) {
    for (var c = 0; c < 3; c++) {
      final v = r.rgb[i * 3 + c] / 255;
      out[c * n + i] = cloth ? (v - mean[c]) / std[c] : v - 0.5;
    }
  }
  return out;
}

/// Parser logits [4,768,768] -> per-class probabilities at image size.
List<Float32List> parsePlanes(Float32List logits, int w, int h) {
  const S = 768, n = S * S;
  final planes = List.generate(4, (_) => Float32List(n));
  final e = Float64List(4);
  for (var i = 0; i < n; i++) {
    var mx = -double.infinity;
    for (var c = 0; c < 4; c++) {
      mx = math.max(mx, logits[c * n + i]);
    }
    var s = 0.0;
    for (var c = 0; c < 4; c++) {
      e[c] = math.exp(logits[c * n + i] - mx);
      s += e[c];
    }
    for (var c = 0; c < 4; c++) {
      planes[c][i] = e[c] / s;
    }
  }
  return planes.map((p) => resizePlane(p, S, S, w, h)).toList();
}

/// IS-Net output [1024*1024] -> min-max normalised saliency at image size.
Float32List saliencyPlane(Float32List y, int w, int h) {
  const S = 1024;
  var lo = double.infinity, hi = -double.infinity;
  for (var i = 0; i < y.length; i++) {
    lo = math.min(lo, y[i]);
    hi = math.max(hi, y[i]);
  }
  final z = Float32List(S * S);
  if (hi - lo > 0.2) {
    for (var i = 0; i < z.length; i++) {
      z[i] = (y[i] - lo) / (hi - lo + 1e-8);
    }
  }
  return resizePlane(z, S, S, w, h);
}

Float32List clothSum(List<Float32List> P) {
  final n = P[0].length, s = Float32List(n);
  for (var i = 0; i < n; i++) {
    s[i] = P[1][i] + P[2][i] + P[3][i];
  }
  return s;
}

RGBImage cropImage(RGBImage img, int x0, int y0, int x1, int y1) {
  final w = x1 - x0, h = y1 - y0, rgb = Uint8List(w * h * 3);
  for (var y = 0; y < h; y++) {
    rgb.setRange(y * w * 3, (y + 1) * w * 3, img.rgb, ((y + y0) * img.w + x0) * 3);
  }
  return RGBImage(w, h, rgb);
}

/// Small subjects worth a second, zoomed parser pass (the parser sees the picture at 768 px).
/// Returns crop rectangles [x0, y0, x1, y1].
List<List<int>> zoomCrops(RGBImage img, List<Float32List> P, Float32List F) {
  final w = img.w, h = img.h;
  final blob = closeMask(or(threshold(F, 0.5), threshold(clothSum(P), 0.5)), w, h, math.max(3, (0.03 * math.max(w, h)).round()));
  final c = components(blob, w, h);
  final order = List<int>.generate(c.n - 1, (i) => i + 1)..sort((a, b) => c.area[b] - c.area[a]);
  final out = <List<int>>[];
  for (final l in order) {
    if (c.area[l] < 0.004 * w * h || out.length >= 2) break;
    final bw = c.x1[l] - c.x0[l] + 1, bh = c.y1[l] - c.y0[l] + 1;
    if (bw * bh > 0.12 * w * h || math.max(bw / w, bh / h) > 0.55) continue;
    final pad = (0.12 * math.max(bw, bh)).round() + 4;
    out.add([math.max(0, c.x0[l] - pad), math.max(0, c.y0[l] - pad), math.min(w, c.x1[l] + pad + 1), math.min(h, c.y1[l] + pad + 1)]);
  }
  return out;
}

/// Paste a zoomed parse back into the full-image planes.
void pasteParse(List<Float32List> P, int w, List<int> rect, List<Float32List> p) {
  final x0 = rect[0], y0 = rect[1], cw = rect[2] - rect[0], ch = rect[3] - rect[1];
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      for (var k = 0; k < 4; k++) {
        P[k][(y + y0) * w + x + x0] = p[k][y * cw + x];
      }
    }
  }
}

const wholeObjectNote = 'no clothing recognised; whole object';

// ============================================================== splitting
double _interfaceSimilarity(Int32List idx, Mask ra, Mask rb, int w, int h, int width) {
  var sa = and(ra, dilate(rb, w, h, width)), sb = and(rb, dilate(ra, w, h, width));
  if (count(sa) < 150 || count(sb) < 150) {
    sa = ra;
    sb = rb;
  }
  return overlap(hist(idx, sa), hist(idx, sb));
}

void _absorbEnclosed(Uint8List cls, Mask S, int w, int h) {
  for (var round = 0; round < 2; round++) {
    var changed = false;
    for (final c in [1, 2, 3]) {
      final m = Uint8List(w * h);
      for (var i = 0; i < m.length; i++) {
        m[i] = cls[i] == c && S[i] != 0 ? 1 : 0;
      }
      final cc = components(m, w, h);
      final order = List<int>.generate(cc.n - 1, (i) => i + 1)..sort((a, b) => cc.area[a] - cc.area[b]);
      for (final l in order) {
        final K = labelMask(cc, (k) => k == l);
        final ring = andNot(dilate(K, w, h, 2), K);
        var ringN = count(ring);
        final x0 = cc.x0[l], x1 = cc.x1[l], y0 = cc.y0[l], y1 = cc.y1[l];
        if (x0 <= 1 || y0 <= 1 || x1 >= w - 2 || y1 >= h - 2) ringN += 2 * (x1 - x0 + y1 - y0);
        if (ringN == 0) continue;
        final tally = [0, 0, 0, 0];
        for (var i = 0; i < ring.length; i++) {
          if (ring[i] != 0) tally[cls[i]]++;
        }
        var best = 0, bc = 0;
        for (final o in [1, 2, 3]) {
          if (o != c && tally[o] > bc) {
            best = o;
            bc = tally[o];
          }
        }
        var bestArea = 0;
        for (var i = 0; i < cls.length; i++) {
          if (cls[i] == best) bestArea++;
        }
        if (best != 0 && bc > 0.6 * ringN && cc.area[l] < 0.35 * bestArea) {
          for (var i = 0; i < K.length; i++) {
            if (K[i] != 0) cls[i] = best;
          }
          changed = true;
        }
      }
    }
    if (!changed) break;
  }
}

class _SplitInfo {
  bool person = false;
  bool fOk = false;
  final List<String> merges = [];
}

List<double> _rows(Mask m, int w, int h) {
  var y0 = h, y1 = -1;
  var sum = 0.0;
  var n = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (m[y * w + x] != 0) {
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
        sum += y;
        n++;
      }
    }
  }
  return [y0.toDouble(), y1.toDouble(), n > 0 ? sum / n : 0];
}

List<Garment> _splitGarments(RGBImage img, List<Float32List> P, Float32List F, Int32List idx, _SplitInfo info) {
  final w = img.w, h = img.h;
  final area = w * h;
  const minFrac = 0.006;
  final clothP = clothSum(P);
  final gRaw = threshold(clothP, 0.5);
  final cc = components(gRaw, w, h);
  final G = labelMask(cc, (l) => cc.area[l] >= minFrac * area);
  if (!any(G)) return [];

  final cls = Uint8List(area);
  for (var i = 0; i < area; i++) {
    if (G[i] == 0) continue;
    var b = 1;
    for (final k in [2, 3]) {
      if (P[k][i] > P[b][i]) b = k;
    }
    cls[i] = b;
  }
  final fb = threshold(F, 0.5);
  info.fOk = count(and(fb, G)) > 0.6 * count(G);
  final subj = closeMask(or(G, fb), w, h, math.max(3, (0.03 * math.max(w, h)).round()));
  final sc = components(subj, w, h);
  final gd = dilate(gRaw, w, h, math.max(2, (w / 150).round()));
  final skin = Uint8List(area);
  for (var i = 0; i < area; i++) {
    skin[i] = isSkin(img.rgb[i * 3], img.rgb[i * 3 + 1], img.rgb[i * 3 + 2]) ? 1 : 0;
  }

  final garments = <Garment>[];
  for (var s = 1; s < sc.n; s++) {
    final S = labelMask(sc, (l) => l == s);
    final gs = and(G, S);
    if (count(gs) < minFrac * area) continue;
    // ---- is somebody wearing this? skin-toned foreground beyond the clothing's hull,
    //      of a different material than the clothing
    var person = false;
    final gr = and(gRaw, S);
    final nonG = andNot(and(S, fb), gd);
    final nN = count(nonG), grN = count(gr);
    if (nN > 50 && grN > 0) {
      final hull = dilate(convexHullFill(gr, w, h), w, h, math.max(2, (w / 100).round()));
      var so = 0;
      for (var i = 0; i < area; i++) {
        if (skin[i] != 0 && nonG[i] != 0 && hull[i] == 0) so++;
      }
      final skinOut = so / grN;
      final sim = overlap(hist(idx, nonG), hist(idx, gr));
      person = skinOut >= 0.02 && (sim < 0.5 || skinOut >= 0.05);
    }
    info.person = info.person || person;

    _absorbEnclosed(cls, S, w, h);
    final regions = <int, Mask>{};
    final areas = <int, int>{};
    for (final c in [1, 2, 3]) {
      final m = Uint8List(area);
      for (var i = 0; i < area; i++) {
        m[i] = cls[i] == c && S[i] != 0 ? 1 : 0;
      }
      regions[c] = m;
      areas[c] = count(m);
    }
    if (person && areas[1]! > 0 && areas[3]! > 0) {
      // the parser often calls a skirt or trousers under a top "full"; by position it is a lower
      final u = _rows(regions[1]!, w, h);
      final f = _rows(regions[3]!, w, h);
      if (f[2] > u[2] && f[0] > u[0] + 0.4 * (u[1] - u[0])) {
        regions[2] = or(regions[2]!, regions[3]!);
        areas[2] = areas[2]! + areas[3]!;
        regions[3] = Uint8List(area);
        areas[3] = 0;
        for (var i = 0; i < area; i++) {
          if (cls[i] == 3 && S[i] != 0) cls[i] = 2;
        }
      }
    }
    var present = [1, 2, 3].where((c) => areas[c]! > 0).toList();
    final width = math.max(6, (0.035 * math.sqrt(count(gs))).round());
    while (present.length > 1) {
      List<num>? best;
      for (var i = 0; i < present.length; i++) {
        for (var j = i + 1; j < present.length; j++) {
          final a = present[i], b = present[j];
          if (!any(and(dilate(regions[a]!, w, h, 3), regions[b]!))) continue;
          final sim = _interfaceSimilarity(idx, regions[a]!, regions[b]!, w, h, width);
          // upper+lower on a person stay two garments; a "full" piece on a person is often a skirt
          // the parser misread, so it needs a much closer colour match to join the top
          final onePiece = a == 3 || b == 3;
          final need = !person ? 0.5 : (onePiece ? 0.72 : 2.0);
          if (sim > need && (best == null || sim > best[0])) best = [sim, a, b];
        }
      }
      if (best == null) break;
      final a = best[1] as int, b = best[2] as int;
      final big = areas[a]! >= areas[b]! ? a : b, small = big == a ? b : a;
      info.merges.add('${classNames[small]}->${classNames[big]} ${(best[0] as double).toStringAsFixed(2)}');
      regions[big] = or(regions[big]!, regions[small]!);
      areas[big] = areas[big]! + areas[small]!;
      regions[small] = Uint8List(area);
      areas[small] = 0;
      present = [1, 2, 3].where((c) => areas[c]! > 0).toList();
    }
    for (final c in present) {
      final m = keepMajor(regions[c]!, w, h, 0.02, 0.0004 * area);
      final n = count(m);
      if (n < minFrac * area) continue;
      var sc2 = 0.0;
      for (var i = 0; i < area; i++) {
        if (m[i] != 0) sc2 += clothP[i];
      }
      garments.add(Garment(label: classNames[c]!, mask: m, score: sc2 / n, subject: s, person: person, notes: []));
    }
  }
  _relabelByGeometry(garments, w, h);
  return garments;
}

void _relabelByGeometry(List<Garment> gs, int w, int h) {
  for (final g in gs) {
    if (g.label != 'full') continue;
    final gr = _rows(g.mask, w, h);
    for (final u in gs) {
      if (u.label != 'upper' || u.subject != g.subject) continue;
      final ur = _rows(u.mask, w, h);
      if (gr[2] > ur[2] && gr[0] > ur[0] + 0.5 * (ur[1] - ur[0])) {
        g.label = 'lower';
        break;
      }
    }
  }
}

List<Garment> _dropPartial(List<Garment> gs, int w, int h, List<String> skipped) {
  if (gs.isEmpty) return gs;
  final biggest = gs.map((g) => count(g.mask)).reduce(math.max);
  final e = math.max(2, (0.012 * math.max(w, h)).round());
  return gs.where((g) {
    var x0 = w, x1 = -1, y0 = h, y1 = -1;
    final top = Uint8List(w), bot = Uint8List(w), lef = Uint8List(h), rig = Uint8List(h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (g.mask[y * w + x] == 0) continue;
        x0 = math.min(x0, x);
        x1 = math.max(x1, x);
        y0 = math.min(y0, y);
        y1 = math.max(y1, y);
        if (y < e) top[x] = 1;
        if (y >= h - e) bot[x] = 1;
        if (x < e) lef[y] = 1;
        if (x >= w - e) rig[y] = 1;
      }
    }
    if (x1 < 0) return false;
    final contact = [count(top), count(bot), count(lef), count(rig)].reduce(math.max);
    final extent = math.max(x1 - x0 + 1, y1 - y0 + 1);
    if (contact > 0.25 * extent && count(g.mask) < 0.3 * biggest) {
      skipped.add('${g.label}: partial garment cut off by the frame');
      return false;
    }
    if (contact > 0.25 * extent) g.notes.add('partly outside the photo');
    return true;
  }).toList();
}

// ============================================================== backdrop & product shots
class Backdrop {
  final Mask bd, col, shadow, sure;
  final bool ok;
  Backdrop(this.bd, this.col, this.shadow, this.sure, this.ok);
}

Mask _floodFromBorder(Mask cand, int w, int h) {
  final c = components(cand, w, h, 4);
  final b = borderLabels(c, w, h);
  return labelMask(c, (l) => b.contains(l));
}

Backdrop backdropMask(RGBImage img, Uint8List lab) {
  final w = img.w, h = img.h, n = w * h;
  final e = math.max(3, (math.min(w, h) / 100).floor());
  final fl = <int>[], fa = <int>[], fbb = <int>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (y < e || y >= h - e || x < e || x >= w - e) {
        final i = y * w + x;
        fl.add(lab[i * 3]);
        fa.add(lab[i * 3 + 1]);
        fbb.add(lab[i * 3 + 2]);
      }
    }
  }
  int median(List<int> v) {
    final s = List<int>.from(v)..sort();
    return s[s.length >> 1];
  }

  final med = [median(fl), median(fa), median(fbb)];
  final fd = List<double>.generate(fl.length, (k) => _hyp3((fl[k] - med[0]).toDouble(), (fa[k] - med[1]).toDouble(), (fbb[k] - med[2]).toDouble()))..sort();
  final spread = fd[(0.9 * (fd.length - 1)).floor()];
  final tol = math.max(6.0, 2.5 * spread), tight = math.max(2.5, 1.2 * spread);
  final cand = Uint8List(n), cand2 = Uint8List(n), shadow = Uint8List(n);
  for (var i = 0; i < n; i++) {
    final L = lab[i * 3], A = lab[i * 3 + 1], B = lab[i * 3 + 2];
    final d = _hyp3((L - med[0]).toDouble(), (A - med[1]).toDouble(), (B - med[2]).toDouble());
    cand[i] = d < tol ? 1 : 0;
    cand2[i] = d < tight ? 1 : 0;
    final chroma = _hyp((A - med[1]).toDouble(), (B - med[2]).toDouble());
    shadow[i] = chroma < 7 && L < med[0] && L > med[0] - 80 ? 1 : 0;
  }
  final bd = _floodFromBorder(cand, w, h);
  final sure = _floodFromBorder(cand2, w, h);
  final frac = count(bd) / n;
  return Backdrop(bd, cand, andNot(shadow, bd), sure, spread < 10 && frac > 0.25 && frac < 0.97);
}

List<Garment> _productGarments(RGBImage img, List<Float32List> P, Float32List F, Uint8List lab, double scale) {
  final w = img.w, h = img.h, n = w * h;
  final G = threshold(clothSum(P), 0.5);
  final B = backdropMask(img, lab);
  // on an empty backdrop the saliency map is stretched from almost nothing and comes out as a
  // spray of specks; closed up, they would make an object of the backdrop. Only real blobs count.
  final fb = keepMajor(threshold(F, 0.5), w, h, 0.01, 0.0005 * n);
  var E = or(G, fb);
  if (B.ok) E = or(E, not(B.bd));
  E = closeMask(E, w, h, math.max(3, (0.02 * math.max(w, h)).round()));
  final c = components(E, w, h);
  var mx = 0;
  for (var l = 1; l < c.n; l++) {
    mx = math.max(mx, c.area[l]);
  }
  final keep = <int>[];
  for (var l = 1; l < c.n; l++) {
    if (c.area[l] >= math.max(0.006 * n, 0.1 * mx)) keep.add(l);
  }
  final t = math.max(2.0, 3.5 * scale).round() + 1;
  final gf = or(G, fb);
  final support = dilate(gf, w, h, 3 * t);
  // nothing far from what either network calls the object (a light strip at the frame edge)
  final reach = dilate(gf, w, h, math.max(4 * t, (0.02 * math.max(w, h)).round()));
  final out = <Garment>[];
  for (final l in keep) {
    var full = keepMajor(and(labelMask(c, (k) => k == l), reach), w, h, 0.05);
    Mask? never;
    final notes = ['product shot: object from parser + saliency + backdrop evidence'];
    if (B.ok) {
      final obj = copyMask(full);
      final objN = count(obj);
      // backdrop-coloured areas inside the object: real backdrop (gap between trouser legs,
      // white beside a white tee) is separated by an edge or has no model support
      final inside = and(B.sure, obj);
      final ic = components(inside, w, h, 4);
      if (ic.n > 1) {
        final rest = andNot(obj, B.sure);
        final labf = Float32List(n * 3);
        for (var i = 0; i < n * 3; i++) {
          labf[i] = lab[i].toDouble();
        }
        final mA = normBlur3(labf, w, h, inside, 2), mB = normBlur3(labf, w, h, rest, 2);
        final ring = andNot(dilate(inside, w, h, 1), inside);
        final cnt = Float32List(ic.n), strong = Float32List(ic.n), sup = Float32List(ic.n);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final i = y * w + x;
            if (ring[i] == 0 || rest[i] == 0) continue;
            var lab0 = 0;
            for (var dy = -1; dy <= 1 && lab0 == 0; dy++) {
              for (var dx = -1; dx <= 1 && lab0 == 0; dx++) {
                final xx = x + dx, yy = y + dy;
                if (xx >= 0 && yy >= 0 && xx < w && yy < h) lab0 = ic.labels[yy * w + xx];
              }
            }
            if (lab0 == 0) continue;
            cnt[lab0]++;
            final d = _hyp3(mA[i * 3] - mB[i * 3], mA[i * 3 + 1] - mB[i * 3 + 1], mA[i * 3 + 2] - mB[i * 3 + 2]);
            if (d > 12) strong[lab0]++;
          }
        }
        for (var i = 0; i < n; i++) {
          if (inside[i] != 0 && support[i] != 0) sup[ic.labels[i]]++;
        }
        final gone = Uint8List(ic.n);
        for (var k = 1; k < ic.n; k++) {
          final s = sup[k] / ic.area[k];
          gone[k] = ic.area[k] > 0.004 * objN && (s < 0.5 || (strong[k] / math.max(1, cnt[k]) > 0.5 && s < 0.8)) ? 1 : 0;
        }
        for (var i = 0; i < n; i++) {
          if (gone[ic.labels[i]] != 0) full[i] = 0;
        }
      }
      final removed = andNot(obj, full);
      final inner = erode(full, w, h, t), outer = dilate(full, w, h, t);
      final leak = dilate(and(andNot(B.bd, B.sure), erode(obj, w, h, 2 * t)), w, h, 5 * t);
      final neutral = dilate(and(or(B.shadow, B.col), erode(full, w, h, 2 * t)), w, h, 5 * t);
      final drop = andNot(andNot(B.shadow, neutral), obj);
      final next = Uint8List(n);
      for (var i = 0; i < n; i++) {
        final band = outer[i] != 0 && inner[i] == 0;
        next[i] = inner[i] != 0 || (band && B.bd[i] == 0 && leak[i] == 0 && drop[i] == 0) || (band && full[i] != 0 && leak[i] != 0) ? 1 : 0;
      }
      full = keepMajor(next, w, h, 0.02);
      // close small bites (white hem on white), but never across real, supported-less backdrop
      final closed = closeMask(full, w, h, math.max(3, (0.012 * math.max(w, h)).round()));
      for (var i = 0; i < n; i++) {
        if (closed[i] != 0 && full[i] == 0 && obj[i] != 0 && removed[i] == 0) full[i] = 1;
      }
      never = andNot(or(or(removed, andNot(B.bd, leak)), andNot(drop, dilate(obj, w, h, 1))), full);
      full = fillHoles(full, w, h, B.col, 0.35);
      notes[0] = 'product shot: outline refined against the backdrop';
    } else {
      full = fillHoles(full, w, h, Uint8List(n), 0.03);
    }
    if (count(full) < 0.006 * n) continue;
    final cls = [0.0, 0.0, 0.0];
    var skinOut = 0, gIn = 0;
    for (var i = 0; i < n; i++) {
      if (full[i] == 0) continue;
      for (var k = 0; k < 3; k++) {
        cls[k] += P[k + 1][i];
      }
      if (G[i] != 0) {
        gIn++;
      } else if (isSkin(img.rgb[i * 3], img.rgb[i * 3 + 1], img.rgb[i * 3 + 2])) {
        skinOut++;
      }
    }
    final fn = count(full);
    if (skinOut > 0.06 * fn && gIn < 0.6 * fn) continue; // a small person the parser could not read
    final mxc = cls.reduce(math.max);
    final best = cls.indexOf(mxc);
    var label = mxc > 0.05 * fn ? classNames[best + 1]! : 'item';
    // busy prints can fool the parser; two separate legs at the bottom mean trousers or shorts
    if ((label == 'upper' || label == 'full') && hasLegs(full, w, h)) {
      label = 'lower';
      notes.add('labelled as bottoms from its shape');
    }
    // trousers photographed flat: the backdrop between the legs, shut in by the outline, is opened
    if (label == 'lower' && B.ok) {
      final opened = openLegGap(full, B.sure, w, h);
      if (!identical(opened, full)) {
        never = never == null ? andNot(full, opened) : or(never, andNot(full, opened));
        full = opened;
        notes.add('opened the gap between the legs');
      }
    }
    out.add(Garment(label: label, mask: full, score: (cls[0] + cls[1] + cls[2]) / fn, subject: l, person: false, notes: notes, never: never));
  }
  return out;
}

/// Trousers on a plain backdrop: the backdrop seen between the legs is often taken into the
/// outline (it is shut in above the hem). Starting from the gap between the legs at the hem, the
/// backdrop-coloured pixels ([sure]) in a band above it are taken out again. Returns [full]
/// itself when there is nothing to open, or when it would take away too much (white trousers on
/// white).
Mask openLegGap(Mask full, Mask sure, int w, int h) {
  final b = maskBox(full, w, h);
  if (b == null) return full;
  final x0 = b[0], y0 = b[1], x1 = b[2], y1 = b[3];
  final gw = x1 - x0 + 1, gh = y1 - y0 + 1;
  // the gap between the legs at the hem: the widest gap between two wide runs
  final int hy = y1 - math.max(1, (0.03 * gh).round());
  final runs = <List<int>>[];
  var start = -1;
  for (var x = x0; x <= x1 + 1; x++) {
    final on = x <= x1 && full[hy * w + x] != 0;
    if (on && start < 0) start = x;
    if (!on && start >= 0) {
      if (x - start >= math.max(2, 0.1 * gw)) runs.add([start, x]);
      start = -1;
    }
  }
  if (runs.length != 2) return full;
  final gapL = runs[0][1], gapR = runs[1][0];
  if (gapR - gapL < math.max(2, 0.01 * gw)) return full;
  // the band above it, where the gap runs up toward the crotch
  final margin = (0.08 * gw).round();
  final bl = math.max(x0, gapL - margin), br = math.min(x1, gapR + margin);
  final top = y0 + (0.18 * gh).round();
  bool open(int x, int y) => x >= bl && x <= br && y >= top && y <= y1 && (full[y * w + x] == 0 || sure[y * w + x] != 0);
  final seen = Uint8List(w * h);
  final stack = <int>[];
  for (var x = gapL; x < gapR; x++) {
    if (open(x, hy)) {
      seen[hy * w + x] = 1;
      stack.add(hy * w + x);
    }
  }
  var removed = 0;
  final out = copyMask(full);
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    if (out[i] != 0) {
      out[i] = 0;
      removed++;
    }
    final x = i % w, y = i ~/ w;
    for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      final xx = x + dx, yy = y + dy;
      if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
      final k = yy * w + xx;
      if (seen[k] != 0 || !open(xx, yy)) continue;
      seen[k] = 1;
      stack.add(k);
    }
  }
  final area = count(full);
  if (removed < 0.002 * area || removed > 0.2 * area) return full;
  return out;
}

/// Do the bottom 30% of the mask's rows mostly split into two or more wide runs (legs)?
bool hasLegs(Mask m, int w, int h) {
  final b = maskBox(m, w, h);
  if (b == null) return false;
  final gw = b[2] - b[0] + 1, gh = b[3] - b[1] + 1;
  if (gh < 0.8 * gw) return false; // too squat for trousers seen whole
  final minRun = math.max(2, (gw * 0.1).round());
  var rows = 0, legged = 0;
  for (var y = b[1] + (gh * 0.72).round(); y <= b[3] - (gh * 0.03).round(); y++) {
    final runs = <List<int>>[]; // [start, end)
    var start = -1;
    for (var x = b[0]; x <= b[2] + 1; x++) {
      final on = x <= b[2] && m[y * w + x] != 0;
      if (on && start < 0) start = x;
      if (!on && start >= 0) {
        if (x - start >= minRun) runs.add([start, x]);
        start = -1;
      }
    }
    rows++;
    // legs: exactly two runs of fair width with a modest gap near the middle (sleeves hang at the
    // far edges with a wide gap; a hem is one run)
    if (runs.length != 2) continue;
    final l = runs[0], r = runs[1];
    final gap = r[0] - l[1], mid = (l[1] + r[0]) / 2 - b[0];
    if (l[1] - l[0] >= 0.18 * gw && r[1] - r[0] >= 0.18 * gw && gap <= 0.45 * gw && mid > 0.35 * gw && mid < 0.65 * gw) legged++;
  }
  return rows > 0 && legged > 0.6 * rows;
}

// ============================================================== worn clothes: leaks, holes, borders
Mask fillHoles(Mask m, int w, int h, Mask seeThrough, double maxFrac) {
  final a = count(m);
  if (a == 0) return m;
  final c = components(not(m), w, h, 4);
  final b = borderLabels(c, w, h);
  final st = Float32List(c.n);
  for (var i = 0; i < m.length; i++) {
    if (seeThrough[i] != 0) st[c.labels[i]]++;
  }
  final out = copyMask(m);
  final fill = Uint8List(c.n);
  for (var l = 1; l < c.n; l++) {
    if (b.contains(l) || c.area[l] > maxFrac * a) continue;
    if (c.area[l] < 0.0015 * a || st[l] / c.area[l] < 0.5) fill[l] = 1;
  }
  for (var i = 0; i < out.length; i++) {
    if (fill[c.labels[i]] != 0) out[i] = 1;
  }
  return out;
}

Mask _cleanMask(Mask m, int w, int h, Float32List? clothP) {
  var out = keepMajor(m, w, h, 0.03);
  if (clothP != null) out = fillHoles(out, w, h, not(threshold(clothP, 0.5)), 0.35);
  return fillHoles(out, w, h, Uint8List(m.length)..fillRange(0, m.length, 1), 0.35);
}

/// Release skin/hair the parser swallowed: colour likelier under the visible body than under the
/// garment's deep interior, thick, and connected to visible body. Adapts to any skin tone.
void _removeBodyLeaks(RGBImage img, List<Garment> gs, Float32List F, double scale, Int32List idx) {
  final w = img.w, h = img.h, n = w * h;
  var all = Uint8List(n);
  for (final g in gs) {
    all = or(all, g.mask);
  }
  final r = math.max(2, (3 * scale).round());
  final body = andNot(threshold(F, 0.7), dilate(all, w, h, r));
  if (count(body) < 0.01 * count(all)) return;
  for (final g in gs) {
    if (!g.person) continue;
    final m0 = g.mask;
    final dt = depthInside(m0, w, h);
    var top = 0.0;
    for (var i = 0; i < n; i++) {
      if (dt[i] > top) top = dt[i];
    }
    final core = Uint8List(n);
    for (var i = 0; i < n; i++) {
      core[i] = m0[i] != 0 && dt[i] > 0.45 * top ? 1 : 0;
    }
    if (count(core) < 200) continue;
    final pg = hist(idx, core);
    var m = copyMask(m0), b = copyMask(body);
    var removed = 0;
    final total = count(m0);
    for (var round = 0; round < 2; round++) {
      final pb = hist(idx, b);
      // smoothed posterior: a tattooed forearm is a mix of skin and ink, so judge neighbourhoods
      final post = Float32List(n);
      for (var i = 0; i < n; i++) {
        if (m[i] != 0) {
          final p = pb[idx[i]];
          post[i] = p / (p + pg[idx[i]] + 1e-9);
        }
      }
      final postS = gaussBlur(post, w, h, 3 * scale);
      var cand = Uint8List(n);
      for (var i = 0; i < n; i++) {
        cand[i] = m[i] != 0 && core[i] == 0 && postS[i] > 0.45 ? 1 : 0;
      }
      cand = and(openMask(closeMask(cand, w, h, r), w, h, math.max(2, (2.5 * scale).round())), m);
      if (!any(cand)) break;
      final bd = dilate(b, w, h, r + 2);
      final cc = components(or(cand, bd), w, h);
      final touch = Uint8List(cc.n);
      for (var i = 0; i < n; i++) {
        if (bd[i] != 0) touch[cc.labels[i]] = 1;
      }
      final leak = Uint8List(n);
      for (var i = 0; i < n; i++) {
        leak[i] = cand[i] != 0 && touch[cc.labels[i]] != 0 ? 1 : 0;
      }
      final ln = count(leak);
      if (ln < 0.002 * total) break;
      m = andNot(m, leak);
      b = or(b, leak);
      removed += ln;
    }
    if (removed > 0 && removed < 0.35 * total) {
      g.mask = m;
      g.notes.add('released ${(100 * removed / total).toStringAsFixed(1)}% skin/hair leak');
    }
  }
}

/// Where a garment borders skin, smooth its outline and pull it in a little: a hair of skin left
/// on the cutout shows, a hair of fabric lost does not.
void _tidySkinBorder(List<Garment> gs, Float32List F, Mask claimed, int w, int h, double scale) {
  final e = math.max(1, (1.5 * scale).round());
  final body = andNot(threshold(F, 0.5), claimed);
  if (!any(body)) return;
  for (final g in gs) {
    if (!g.person) continue;
    final zone = and(dilate(body, w, h, 3 * e), dilate(g.mask, w, h, 3 * e));
    if (!any(zone)) continue;
    final mf = Float32List(g.mask.length);
    for (var i = 0; i < mf.length; i++) {
      mf[i] = g.mask[i].toDouble();
    }
    final sm = gaussBlur(mf, w, h, 1.6 * e);
    var m = Uint8List(mf.length);
    for (var i = 0; i < m.length; i++) {
      m[i] = zone[i] != 0 ? (sm[i] > 0.5 ? 1 : 0) : g.mask[i];
    }
    m = andNot(m, dilate(andNot(body, m), w, h, e));
    g.mask = m;
  }
}

// ============================================================== occlusion completion
/// Where does the garment continue under something covering it (hand, arm, bag)?
/// Holes fully surrounded by the garment, and "bites" in the outline rebuilt from straight edges
/// or convex corners. Only covered pixels are claimed, never background.
Mask amodalRegion(Mask M, Mask occ, String label, double thin, int w, int h) {
  final area = count(M);
  final out = Uint8List(w * h);
  if (area == 0 || !any(occ)) return out;
  var bx0 = w, bx1 = -1, by0 = h, by1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (M[y * w + x] != 0) {
        bx0 = math.min(bx0, x);
        bx1 = math.max(bx1, x);
        by0 = math.min(by0, y);
        by1 = math.max(by1, y);
      }
    }
  }
  final gh = by1 - by0 + 1, gw = bx1 - bx0 + 1;
  bool isOpening(Mask reg) {
    var sx = 0.0, sy = 0.0;
    var k = 0;
    for (var i = 0; i < reg.length; i++) {
      if (reg[i] != 0) {
        sx += i % w;
        sy += i ~/ w;
        k++;
      }
    }
    if (k == 0) return false;
    final cy = sy / k, cx = sx / k;
    if (label == 'upper' || label == 'full') return cy < by0 + 0.3 * gh && (cx - (bx0 + bx1) / 2).abs() < 0.3 * gw;
    return cy < by0 + 0.04 * gh;
  }

  final occd = dilate(occ, w, h, 2);
  // holes
  final hc = components(not(M), w, h, 4);
  final hb = borderLabels(hc, w, h);
  for (var l = 1; l < hc.n; l++) {
    if (hb.contains(l) || hc.area[l] >= 0.2 * area) continue;
    final comp = labelMask(hc, (k) => k == l);
    if (count(and(comp, occd)) > 0.6 * hc.area[l] && !isOpening(comp)) {
      for (var i = 0; i < out.length; i++) {
        if (comp[i] != 0) out[i] = 1;
      }
    }
  }
  // bites along the outer contour
  final main = keepMajor(M, w, h, 1);
  final cnt = traceContour(main, w, h);
  if (cnt.length < 40) return out;
  var s2 = 0.0;
  for (var i = 0; i < cnt.length; i++) {
    final p1 = cnt[i], p2 = cnt[(i + 1) % cnt.length];
    s2 += p1[0] * p2[1] - p2[0] * p1[1];
  }
  final orient = s2 == 0 ? 1.0 : s2.sign;
  final vidx = simplifyClosed(cnt, 1.2 * thin);
  final poly = vidx.map((i) => cnt[i]).toList();
  final K = poly.length;
  if (K < 4) return out;
  final lmin = 3 * thin;
  final cands = <MapEntry<int, Mask>>[];
  List<double> norm(double x, double y) {
    var l = _hyp(x, y);
    if (l == 0) l = 1;
    return [x / l, y / l];
  }

  for (var i = 0; i < K; i++) {
    final a0 = poly[i], a1 = poly[(i + 1) % K];
    final la = _hyp(a1[0] - a0[0], a1[1] - a0[1]);
    if (la < lmin) continue;
    final dA = norm(a1[0] - a0[0], a1[1] - a0[1]);
    for (var mstep = 2; mstep < math.min(12, K - 1); mstep++) {
      final j = (i + mstep) % K;
      final b0 = poly[j], b1 = poly[(j + 1) % K];
      final lb = _hyp(b1[0] - b0[0], b1[1] - b0[1]);
      if (lb < lmin) continue;
      final dB = norm(b1[0] - b0[0], b1[1] - b0[1]);
      final gap = [b0[0] - a1[0], b0[1] - a1[1]];
      final gl = _hyp(gap[0], gap[1]);
      if (gl < 2 * thin || gl > 0.6 * math.max(gh, gw)) continue;
      final gu = [gap[0] / gl, gap[1] / gl];
      List<Pt>? path;
      if (dA[0] * gu[0] + dA[1] * gu[1] > 0.94 && dB[0] * gu[0] + dB[1] * gu[1] > 0.94) {
        path = [a1, b0];
      } else {
        final turn = dA[0] * dB[1] - dA[1] * dB[0];
        if (turn.abs() > 0.2 && turn.sign == orient) {
          final det = dA[0] * dB[1] - dB[0] * dA[1];
          final tt = (gap[0] * dB[1] - dB[0] * gap[1]) / det;
          final uu = (dA[0] * gap[1] - gap[0] * dA[1]) / det;
          final lim = 0.3 * math.max(gh, gw);
          if (tt > 0 && tt <= math.min(la, lim) && uu > 0 && uu <= math.min(lb, lim)) {
            path = [
              a1,
              [a1[0] + tt * dA[0], a1[1] + tt * dA[1]],
              b0,
            ];
          }
        }
      }
      if (path == null) continue;
      final i0 = vidx[(i + 1) % K], i1 = vidx[j];
      final detour = i1 >= i0 ? cnt.sublist(i0, i1 + 1) : [...cnt.sublist(i0), ...cnt.sublist(0, i1 + 1)];
      if (detour.length < 3) continue;
      final pg = [...detour, ...path.sublist(1, path.length - 1).reversed];
      final pm = fillPolygon(pg, w, h);
      final reg = andNot(pm, M);
      final ra = count(reg);
      if (ra < math.max(12, 0.003 * area) || ra > 0.15 * area) continue;
      if (count(and(pm, M)) > 0.35 * count(pm)) continue;
      final dm = fillPolygon(detour, w, h);
      if (count(and(andNot(dm, M), occd)) < 0.2 * ra) continue;
      if (count(and(reg, occd)) < 0.8 * ra) continue;
      if (isOpening(reg)) continue;
      cands.add(MapEntry(ra, and(reg, occd)));
    }
  }
  var total = count(out);
  cands.sort((a, b) => b.key - a.key);
  for (final c in cands) {
    final ra = c.key, reg = c.value;
    if (count(and(reg, out)) > 0.2 * ra || total + ra > 0.2 * area) continue;
    for (var i = 0; i < out.length; i++) {
      if (reg[i] != 0) out[i] = 1;
    }
    total += ra;
  }
  return out;
}

/// Patch-based fill: every synthesised pixel is copied from a real patch of the same garment,
/// filling from the rim inwards (no generative model).
(Uint8List, Mask) patchFill(Uint8List rgb, int w, int h, Mask fill, Mask source, [int patch = 7, int seed = 7]) {
  final out = Uint8List.fromList(rgb);
  final valid = andNot(source, fill);
  final half = patch >> 1;
  final srcOk = erode(valid, w, h, half);
  final srcList = <int>[];
  for (var i = 0; i < srcOk.length; i++) {
    if (srcOk[i] != 0) srcList.add(i);
  }
  final remaining = copyMask(fill);
  if (srcList.isEmpty) return (out, remaining);
  var rnd = seed;
  double rand() {
    rnd = (rnd * 1103515245 + 12345) & 0x7fffffff;
    return rnd / 0x7fffffff;
  }

  final known = copyMask(valid);
  final offX = Int32List(w * h), offY = Int32List(w * h);
  double ssd(int x, int y, int sx, int sy) {
    var s = 0.0;
    var k = 0;
    for (var dy = -half; dy <= half; dy++) {
      for (var dx = -half; dx <= half; dx++) {
        final tx = x + dx, ty = y + dy, qx = sx + dx, qy = sy + dy;
        if (tx < 0 || ty < 0 || tx >= w || ty >= h || qx < 0 || qy < 0 || qx >= w || qy >= h) continue;
        final ti = ty * w + tx;
        if (known[ti] == 0) continue;
        final a = ti * 3, b = (qy * w + qx) * 3;
        final d0 = out[a] - out[b], d1 = out[a + 1] - out[b + 1], d2 = out[a + 2] - out[b + 2];
        s += d0 * d0 + d1 * d1 + d2 * d2;
        k++;
      }
    }
    return k > 0 ? s / k + 0.02 * ((sx - x) * (sx - x) + (sy - y) * (sy - y)) : double.infinity;
  }

  for (var iter = 0; iter < 4 * math.max(w, h) && any(remaining); iter++) {
    final front = <int>[];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (remaining[i] == 0) continue;
        var nb = false;
        for (var dy = -1; dy <= 1 && !nb; dy++) {
          for (var dx = -1; dx <= 1 && !nb; dx++) {
            final xx = x + dx, yy = y + dy;
            if (xx >= 0 && yy >= 0 && xx < w && yy < h && known[yy * w + xx] != 0) nb = true;
          }
        }
        if (nb) front.add(i);
      }
    }
    if (front.isEmpty) break;
    final writes = <int>[];
    for (final i in front) {
      final x = i % w, y = i ~/ w;
      var best = -1;
      var bv = double.infinity;
      // coherence: try the offsets used by already-filled neighbours
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx, yy = y + dy;
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          final ni = yy * w + xx;
          if (known[ni] == 0 || fill[ni] == 0) continue;
          final sx = x + offX[ni], sy = y + offY[ni];
          if (sx < 0 || sy < 0 || sx >= w || sy >= h || srcOk[sy * w + sx] == 0) continue;
          final v = ssd(x, y, sx, sy);
          if (v < bv) {
            bv = v;
            best = sy * w + sx;
          }
        }
      }
      // random search, nearby first
      for (var t = 0; t < 40; t++) {
        int q;
        if (t < 28) {
          final R = 6 + t * 4;
          final sx = (x + (rand() * 2 - 1) * R).round(), sy = (y + (rand() * 2 - 1) * R).round();
          if (sx < 0 || sy < 0 || sx >= w || sy >= h || srcOk[sy * w + sx] == 0) continue;
          q = sy * w + sx;
        } else {
          q = srcList[(rand() * srcList.length).floor().clamp(0, srcList.length - 1)];
        }
        final v = ssd(x, y, q % w, q ~/ w);
        if (v < bv) {
          bv = v;
          best = q;
        }
      }
      if (best >= 0) {
        writes.add(i);
        writes.add(best);
      }
    }
    if (writes.isEmpty) break;
    for (var k = 0; k < writes.length; k += 2) {
      final i = writes[k], q = writes[k + 1];
      out[i * 3] = out[q * 3];
      out[i * 3 + 1] = out[q * 3 + 1];
      out[i * 3 + 2] = out[q * 3 + 2];
      offX[i] = (q % w) - (i % w);
      offY[i] = (q ~/ w) - (i ~/ w);
      known[i] = 1;
      remaining[i] = 0;
    }
  }
  return (out, remaining);
}

void _completeOcclusions(RGBImage img, List<Garment> gs, Float32List F, Mask claimed, double scale) {
  final w = img.w, h = img.h;
  final t = math.max(2, (2.5 * scale).round());
  final occFull = andNot(dilate(andNot(threshold(F, 0.5), dilate(claimed, w, h, t)), w, h, t + 1), claimed);
  for (final g in gs) {
    if (!g.person || !any(g.mask)) continue;
    var x0 = w, x1 = -1, y0 = h, y1 = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (g.mask[y * w + x] != 0) {
          x0 = math.min(x0, x);
          x1 = math.max(x1, x);
          y0 = math.min(y0, y);
          y1 = math.max(y1, y);
        }
      }
    }
    final pad = (0.15 * math.max(y1 - y0, x1 - x0)).round() + 12;
    x0 = math.max(0, x0 - pad);
    y0 = math.max(0, y0 - pad);
    x1 = math.min(w, x1 + pad + 1);
    y1 = math.min(h, y1 + pad + 1);
    final cw = x1 - x0, ch = y1 - y0;
    Mask sub(Mask m) {
      final o = Uint8List(cw * ch);
      for (var y = 0; y < ch; y++) {
        o.setRange(y * cw, (y + 1) * cw, m, (y + y0) * w + x0);
      }
      return o;
    }

    final M = sub(g.mask), occ = sub(occFull);
    final thin = math.max(2.0, 3.5 * scale);
    var omega = amodalRegion(M, occ, g.label, thin, cw, ch);
    final mn = count(M);
    if (count(omega) < math.max(12, 0.003 * mn)) continue;
    final band = thin.round() + 2;
    var fill = dilate(omega, cw, ch, band);
    final crop = cropImage(img, x0, y0, x1, y1);
    final res = patchFill(crop.rgb, cw, ch, fill, andNot(erode(M, cw, ch, band + 1), fill), 7);
    if (any(res.$2)) {
      omega = andNot(omega, dilate(res.$2, cw, ch, band));
      fill = andNot(fill, res.$2);
      if (count(omega) < math.max(12, 0.003 * mn)) continue;
    }
    final image = g.image ?? Uint8List.fromList(img.rgb);
    final newMask = copyMask(g.mask);
    var added = 0;
    for (var y = 0; y < ch; y++) {
      for (var x = 0; x < cw; x++) {
        final ci = y * cw + x, gi = (y + y0) * w + x + x0;
        if (fill[ci] != 0) {
          image[gi * 3] = res.$1[ci * 3];
          image[gi * 3 + 1] = res.$1[ci * 3 + 1];
          image[gi * 3 + 2] = res.$1[ci * 3 + 2];
        }
        if (omega[ci] != 0 && (claimed[gi] == 0 || g.mask[gi] != 0) && newMask[gi] == 0) {
          newMask[gi] = 1;
          added++;
        }
      }
    }
    g.image = image;
    g.mask = newMask;
    g.notes.add('reconstructed ${(100 * added / count(newMask)).toStringAsFixed(1)}% hidden behind a hand/arm');
  }
}

// ============================================================== matting
/// Masked (normalised) blur of a 3-channel interleaved image, extended outwards.
Float32List normBlur3(Float32List img, int w, int h, Mask mask, double sigma) {
  final n = w * h;
  final out = Float32List(n * 3), wsum = Float32List(n);
  final mf = Float32List(n);
  for (var i = 0; i < n; i++) {
    mf[i] = mask[i].toDouble();
  }
  final ch = List.generate(3, (c) {
    final p = Float32List(n);
    for (var i = 0; i < n; i++) {
      p[i] = img[i * 3 + c] * mf[i];
    }
    return p;
  });
  for (final sw in [
    [sigma, 1.0],
    [sigma * 3, 1e-3],
    [sigma * 10, 1e-6],
  ]) {
    final s = sw[0], wt = sw[1];
    final k = _wideBlur(mf, w, h, s);
    for (var c = 0; c < 3; c++) {
      final b = _wideBlur(ch[c], w, h, s);
      for (var i = 0; i < n; i++) {
        out[i * 3 + c] += wt * b[i];
      }
    }
    for (var i = 0; i < n; i++) {
      wsum[i] += wt * k[i];
    }
  }
  for (var i = 0; i < n; i++) {
    final d = math.max(wsum[i], 1e-12);
    out[i * 3] /= d;
    out[i * 3 + 1] /= d;
    out[i * 3 + 2] /= d;
  }
  return out;
}

/// Gaussian blur; wide ones run on a shrunken copy (they only fill in far-away areas).
Float32List _wideBlur(Float32List src, int w, int h, double sigma) {
  final f = (sigma / 3).floor();
  if (f < 2 || w < 4 * f || h < 4 * f) return gaussBlur(src, w, h, sigma);
  final sw = (w / f).ceil(), sh = (h / f).ceil();
  final small = Float32List(sw * sh);
  for (var y = 0; y < sh; y++) {
    final y0 = y * f, y1 = math.min(h, y0 + f);
    for (var x = 0; x < sw; x++) {
      final x0 = x * f, x1 = math.min(w, x0 + f);
      var acc = 0.0;
      for (var yy = y0; yy < y1; yy++) {
        for (var xx = x0; xx < x1; xx++) {
          acc += src[yy * w + xx];
        }
      }
      small[y * sw + x] = acc / ((y1 - y0) * (x1 - x0));
    }
  }
  return resizePlane(gaussBlur(small, sw, sh, sigma / f), sw, sh, w, h);
}

/// Colour-guided filter (He et al.): the alpha follows real colour edges in the image.
Float32List _guidedFilter(Float32List I, Float32List p, int w, int h, int r, double eps) {
  final n = w * h;
  final ir = Float32List(n), ig = Float32List(n), ib = Float32List(n);
  for (var i = 0; i < n; i++) {
    ir[i] = I[i * 3];
    ig[i] = I[i * 3 + 1];
    ib[i] = I[i * 3 + 2];
  }
  Float32List mul(Float32List a, Float32List b) {
    final o = Float32List(n);
    for (var i = 0; i < n; i++) {
      o[i] = a[i] * b[i];
    }
    return o;
  }

  Float32List B(Float32List a) => boxBlur(a, w, h, r);
  final mR = B(ir), mG = B(ig), mB = B(ib), mP = B(p);
  final mRP = B(mul(ir, p)), mGP = B(mul(ig, p)), mBP = B(mul(ib, p));
  final vRR = B(mul(ir, ir)), vRG = B(mul(ir, ig)), vRB = B(mul(ir, ib)), vGG = B(mul(ig, ig)), vGB = B(mul(ig, ib)), vBB = B(mul(ib, ib));
  final aR = Float32List(n), aG = Float32List(n), aB = Float32List(n), bb = Float32List(n);
  for (var i = 0; i < n; i++) {
    final cR = mRP[i] - mR[i] * mP[i], cG = mGP[i] - mG[i] * mP[i], cB = mBP[i] - mB[i] * mP[i];
    final s11 = vRR[i] - mR[i] * mR[i] + eps, s12 = vRG[i] - mR[i] * mG[i], s13 = vRB[i] - mR[i] * mB[i];
    final s22 = vGG[i] - mG[i] * mG[i] + eps, s23 = vGB[i] - mG[i] * mB[i], s33 = vBB[i] - mB[i] * mB[i] + eps;
    final i11 = s22 * s33 - s23 * s23, i12 = s13 * s23 - s12 * s33, i13 = s12 * s23 - s13 * s22;
    final i22 = s11 * s33 - s13 * s13, i23 = s13 * s12 - s11 * s23, i33 = s11 * s22 - s12 * s12;
    var det = s11 * i11 + s12 * i12 + s13 * i13;
    if (det == 0) det = 1e-12;
    aR[i] = (i11 * cR + i12 * cG + i13 * cB) / det;
    aG[i] = (i12 * cR + i22 * cG + i23 * cB) / det;
    aB[i] = (i13 * cR + i23 * cG + i33 * cB) / det;
    bb[i] = mP[i] - aR[i] * mR[i] - aG[i] * mG[i] - aB[i] * mB[i];
  }
  final maR = B(aR), maG = B(aG), maB = B(aB), mb = B(bb);
  final q = Float32List(n);
  for (var i = 0; i < n; i++) {
    q[i] = maR[i] * ir[i] + maG[i] * ig[i] + maB[i] * ib[i] + mb[i];
  }
  return q;
}

class Matte {
  final Float32List alpha;
  final Uint8List rgb;
  final List<int> bbox;
  Matte(this.alpha, this.rgb, this.bbox);
}

Matte matteGarment(Uint8List src, int w, int h, Mask mask, double scale, [Mask? never]) {
  var x0 = w, x1 = -1, y0 = h, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (mask[y * w + x] != 0) {
        x0 = math.min(x0, x);
        x1 = math.max(x1, x);
        y0 = math.min(y0, y);
        y1 = math.max(y1, y);
      }
    }
  }
  final r = math.max(2, (3 * scale).round());
  final pad = 3 * r + 4;
  x0 = math.max(0, x0 - pad);
  y0 = math.max(0, y0 - pad);
  x1 = math.min(w, x1 + pad + 1);
  y1 = math.min(h, y1 + pad + 1);
  final cw = x1 - x0, ch = y1 - y0, n = cw * ch;
  final m = Uint8List(n), im = Float32List(n * 3);
  final nv = never != null ? Uint8List(n) : null;
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      final ci = y * cw + x, gi = (y + y0) * w + x + x0;
      m[ci] = mask[gi];
      if (nv != null) nv[ci] = never![gi];
      for (var c = 0; c < 3; c++) {
        im[ci * 3 + c] = src[gi * 3 + c] / 255;
      }
    }
  }
  var fg = erode(m, cw, ch, r);
  final bgBase = not(dilate(m, cw, ch, r));
  final thinPart = andNot(m, dilate(fg, cw, ch, r + 1));
  if (any(thinPart)) fg = or(fg, and(erode(m, cw, ch, math.max(1, (r / 3).round())), thinPart));
  final bg = nv != null ? or(bgBase, andNot(nv, fg)) : bgBase;
  // geometric prior: anti-aliased hard edge
  final dIn = sqDistanceTo(not(m), cw, ch), dOut = sqDistanceTo(m, cw, ch);
  final prior = Float32List(n);
  for (var i = 0; i < n; i++) {
    prior[i] = (0.5 + (math.sqrt(dIn[i]) - math.sqrt(dOut[i])) / 2).clamp(0.0, 1.0);
  }
  // colour edges where the two sides differ, geometric edge where they do not
  final sig = math.max(1.0, r * 0.8);
  final fgMean = normBlur3(im, cw, ch, fg, sig), bgMean = normBlur3(im, cw, ch, bg, sig);
  final q = _guidedFilter(im, prior, cw, ch, r, 1e-3);
  final alpha = Float32List(n);
  for (var i = 0; i < n; i++) {
    if (fg[i] != 0) {
      alpha[i] = 1;
      continue;
    }
    if (bg[i] != 0) {
      alpha[i] = 0;
      continue;
    }
    final d0 = fgMean[i * 3] - bgMean[i * 3], d1 = fgMean[i * 3 + 1] - bgMean[i * 3 + 1], d2 = fgMean[i * 3 + 2] - bgMean[i * 3 + 2];
    final d2s = d0 * d0 + d1 * d1 + d2 * d2;
    final contrast = d2s / (d2s + 0.05 * 0.05);
    alpha[i] = (contrast * q[i] + (1 - contrast) * prior[i]).clamp(0.0, 1.0);
  }
  // colour decontamination: I = a*Fg + (1-a)*Bg  ->  Fg
  final bgMask = Uint8List(n), solid = Uint8List(n);
  for (var i = 0; i < n; i++) {
    bgMask[i] = bg[i] != 0 || alpha[i] < 0.02 ? 1 : 0;
    solid[i] = alpha[i] > 0.98 ? 1 : 0;
  }
  final bgc = normBlur3(im, cw, ch, bgMask, sig), fg0 = normBlur3(im, cw, ch, solid, sig);
  final out = Uint8List(n * 3);
  for (var i = 0; i < n; i++) {
    final a = alpha[i];
    for (var c = 0; c < 3; c++) {
      final I = im[i * 3 + c];
      double v;
      if (a > 0.98) {
        v = I;
      } else {
        final f = ((I - (1 - a) * bgc[i * 3 + c]) / math.max(a, 0.08)).clamp(0.0, 1.0);
        final conf = ((a - 0.08) / 0.5).clamp(0.0, 1.0);
        v = conf * f + (1 - conf) * fg0[i * 3 + c];
      }
      out[i * 3 + c] = clamp8(v * 255);
    }
  }
  return Matte(alpha, out, [x0, y0, x1, y1]);
}

// ============================================================== driver
class ExtractOptions {
  final bool complete;
  final bool keepPartial;
  const ExtractOptions({this.complete = true, this.keepPartial = false});
}

typedef Progress = void Function(String stage, double fraction);

/// Everything after the two networks: deterministic, testable from cached model outputs.
ExtractResult postProcess(RGBImage img, List<Float32List> P, Float32List F, [ExtractOptions opts = const ExtractOptions(), Progress? progress]) {
  final say = progress ?? (_, _) {};
  final w = img.w, h = img.h;
  final timings = <String, int>{};
  final sw = Stopwatch()..start();
  void lap(String k) {
    timings[k] = sw.elapsedMilliseconds;
    sw.reset();
  }

  final scale = math.max(w, h) / 768;
  final lab = labImage(img);
  final idx = binIndex(lab, w * h);
  final info = _SplitInfo();
  var garments = _splitGarments(img, P, F, idx, info);
  lap('split');
  say('Cleaning edges', 0.7);
  final skipped = <String>[];
  var mode = 'worn';
  if (!info.person) {
    final pg = _productGarments(img, P, F, lab, scale);
    if (pg.isNotEmpty) {
      garments = pg;
      mode = 'product';
    } else if (garments.isEmpty) {
      // nothing the parser recognises: each large salient object becomes one item
      final c = components(threshold(F, 0.5), w, h);
      garments = [];
      for (var l = 1; l < c.n; l++) {
        if (c.area[l] >= 0.06 * w * h) {
          garments.add(
            Garment(label: 'item', mask: labelMask(c, (k) => k == l), score: 0.5, subject: l, person: false, notes: [wholeObjectNote]),
          );
        }
      }
      mode = garments.isNotEmpty ? 'product' : 'none';
    } else {
      mode = 'product';
    }
    lap('product');
  } else {
    _removeBodyLeaks(img, garments, F, scale, idx);
    lap('leaks');
  }
  var claimed = Uint8List(w * h);
  for (final g in garments) {
    claimed = or(claimed, g.mask);
  }
  if (!opts.keepPartial) garments = _dropPartial(garments, w, h, skipped);
  final clothP = clothSum(P);
  for (final g in garments) {
    g.mask = _cleanMask(g.mask, w, h, g.person ? clothP : null);
  }
  garments = garments.where((g) => any(g.mask)).toList();
  if (info.person && info.fOk) {
    final t2 = math.max(2.0, 3.5 * scale).round();
    final fgd = dilate(threshold(F, 0.5), w, h, 2 * t2 + 1);
    for (final g in garments) {
      if (!g.person) continue;
      final total = count(g.mask), inside = count(and(g.mask, fgd));
      if (inside > 0.75 * total && total - inside > 0.003 * total) {
        g.mask = keepMajor(and(g.mask, fgd), w, h, 0.03);
        g.notes.add('trimmed ${(100 * (total - inside) / total).toStringAsFixed(1)}% backdrop outside the person');
      }
    }
  }
  if (info.person) {
    _tidySkinBorder(garments, F, claimed, w, h, scale);
    if (opts.complete) {
      say('Rebuilding hidden parts', 0.78);
      _completeOcclusions(img, garments, F, claimed, scale);
      lap('complete');
    }
  }
  if (!info.person) garments = joinPairs(garments, lab, w, h);
  say('Refining edges', 0.86);
  for (final g in garments) {
    final r = matteGarment(g.image ?? img.rgb, w, h, g.mask, scale, g.never);
    g.alpha = r.alpha;
    g.rgb = r.rgb;
    g.bbox = r.bbox;
    g.colours = analyseColours(r.rgb, r.alpha);
  }
  lap('matte');
  // order: per subject, top to bottom
  garments.sort((a, b) => a.subject != b.subject ? a.subject - b.subject : a.bbox![1] - b.bbox![1]);
  return ExtractResult(w, h, mode, info.person, garments, skipped, timings, {'merges': info.merges, 'fOk': info.fOk});
}

/// A pair photographed apart (two earrings, two shoes side by side) is found as two separate
/// objects, but it is one thing to keep and try on: each such pair of items (about the same size
/// and colour, side by side, close together) becomes one item. [lab]: the photo in 8-bit Lab.
List<Garment> joinPairs(List<Garment> gs, Uint8List lab, int w, int h) {
  final items = [
    for (final g in gs)
      if (g.label == 'item') g,
  ];
  if (items.length < 2) return gs;
  final box = {for (final g in items) g: maskBox(g.mask, w, h)};
  final area = {for (final g in items) g: count(g.mask)};
  final colour = <Garment, List<double>>{};
  for (final g in items) {
    final sum = [0.0, 0.0, 0.0];
    var n = 0;
    for (var i = 0; i < w * h; i++) {
      if (g.mask[i] == 0) continue;
      sum[0] += lab[i * 3] * 100 / 255;
      sum[1] += lab[i * 3 + 1] - 128.0;
      sum[2] += lab[i * 3 + 2] - 128.0;
      n++;
    }
    colour[g] = [for (final v in sum) v / math.max(1, n)];
  }
  bool pair(Garment a, Garment b) {
    final ba = box[a], bb = box[b];
    if (ba == null || bb == null) return false;
    final wa = ba[2] - ba[0] + 1.0, ha = ba[3] - ba[1] + 1.0, wb = bb[2] - bb[0] + 1.0, hb = bb[3] - bb[1] + 1.0;
    bool near(double p, double q) => math.max(p, q) <= 1.4 * math.min(p, q);
    if (!near(wa, wb) || !near(ha, hb) || !near(area[a]!.toDouble(), area[b]!.toDouble())) return false;
    // side by side: overlapping in height, and close (narrow drop earrings are often laid out
    // further apart than they are wide)
    final overlapY = math.min(ba[3], bb[3]) - math.max(ba[1], bb[1]) + 1;
    if (overlapY < 0.5 * math.min(ha, hb)) return false;
    final gap = math.max(ba[0], bb[0]) - math.min(ba[2], bb[2]) - 1;
    if (gap > math.max(1.5 * math.max(wa, wb), 0.8 * math.max(ha, hb))) return false;
    final ca = colour[a]!, cb = colour[b]!;
    return _hyp3(ca[0] - cb[0], ca[1] - cb[1], ca[2] - cb[2]) < 18;
  }

  final gone = <Garment>{};
  for (var i = 0; i < items.length; i++) {
    final a = items[i];
    if (gone.contains(a)) continue;
    for (var k = i + 1; k < items.length; k++) {
      final b = items[k];
      if (gone.contains(b) || !pair(a, b)) continue;
      // each one's "certainly not this object" covers the other one (grey and white parts
      // included): only what is outside both stays excluded
      final na = a.never, nb = b.never;
      final keepA = na == null ? null : andNot(na, b.mask), keepB = nb == null ? null : andNot(nb, a.mask);
      a.never = keepA == null ? keepB : (keepB == null ? keepA : or(keepA, keepB));
      a.mask = or(a.mask, b.mask);
      a.notes.add('a pair: two matching objects side by side, kept as one');
      gone.add(b);
      break;
    }
  }
  return [
    for (final g in gs)
      if (!gone.contains(g)) g,
  ];
}

/// Is [g] a whole person kept as one object because no clothes were recognised on them (its box
/// holds the shoulders and hips of the person the pose finder saw; [joints]: x, y pairs, shoulders
/// first, hips 7th and 8th, ankles last)?
bool isUnreadPerson(Garment g, List<double> joints) {
  final b = g.bbox;
  if (g.label != 'item' || b == null || joints.length < 24 || !g.notes.contains(wholeObjectNote)) return false;
  bool inside(int k) => joints[2 * k] >= b[0] && joints[2 * k] < b[2] && joints[2 * k + 1] >= b[1] && joints[2 * k + 1] < b[3];
  // a body, not a pose the finder imagined on an object (an upright watch strap): the legs hang
  // below the hips, at least about as long as the torso
  double y(int a, int c) => (joints[2 * a + 1] + joints[2 * c + 1]) / 2;
  final torso = y(6, 7) - y(0, 1), legs = y(10, 11) - y(6, 7);
  return torso > 0 && legs >= 0.8 * torso && inside(0) && inside(1) && inside(6) && inside(7);
}
