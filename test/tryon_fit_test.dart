import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/tryon/fit.dart';
import 'package:fitted/tryon/scene.dart' show FitAdjust;
import 'package:flutter_test/flutter_test.dart';

/// The fit must match the reference implementation (the one whose results were checked by eye
/// on real photos): same skeletons, same mesh, for flat-lays, worn cutouts, trousers and skirts.
void main() {
  final ref = jsonDecode(File('test/fixtures/tryon_fit.json').readAsStringSync()) as Map<String, dynamic>;
  List<V2> pts(Object? l) => [for (final p in l as List) V2((p[0] as num).toDouble(), (p[1] as num).toDouble())];

  GarmentMask shape(Map<String, dynamic> s) {
    final w = s['w'] as int, h = s['h'] as int;
    final a = Uint8List(w * h);
    for (final r in s['rects'] as List) {
      for (var y = r[1] as int; y < (r[3] as int); y++) {
        a.fillRange(y * w + (r[0] as int), y * w + (r[2] as int), 1);
      }
    }
    return GarmentMask(w, h, a);
  }

  for (final c in (ref['cases'] as List).cast<Map<String, dynamic>>()) {
    final name = '${c['shape']} on a ${c['body']} body${c['worn'] == true ? ' (worn cutout)' : ''}';
    test('fit matches the reference: $name', () {
      final s = (ref['shapes'] as Map)[c['shape']] as Map<String, dynamic>;
      final mesh = fitGarment(
        shape(s),
        pts((ref['bodies'] as Map)[c['body']]),
        lower: s['lower'] as bool,
        wearer: c['worn'] == true ? pts(ref['wearer']) : null,
      );
      expect(mesh.skeleton.s, closeTo((c['s'] as num).toDouble(), 1e-6));
      final g = pts(c['G']), t = pts(c['T']);
      // (trousers leave the unused arm joints at zero)
      for (var i = 0; i < jointCount; i++) {
        expect((mesh.skeleton.g[i] - g[i]).len, lessThan(0.75), reason: 'garment joint $i: ${mesh.skeleton.g[i]} vs ${g[i]}');
        expect((mesh.skeleton.t[i] - t[i]).len, lessThan(0.01), reason: 'body joint $i');
      }
      expect(mesh.src.length ~/ 2, c['n']);
      expect(mesh.indices.length ~/ 3, c['tris']);
      final dst = (c['dst'] as List).cast<num>();
      var worst = 0.0;
      for (var k = 0; k * 2 < dst.length; k++) {
        final i = k * 7;
        final d = V2(mesh.dst[i * 2] - dst[k * 2], mesh.dst[i * 2 + 1] - dst[k * 2 + 1]).len;
        if (d > worst) worst = d;
      }
      expect(worst, lessThan(1.5), reason: 'mesh corners drift from the reference');
    });
  }

  test('a tee lands on the shoulders and its sleeves follow the arms', () {
    final s = (ref['shapes'] as Map)['tee'] as Map<String, dynamic>;
    final body = pts((ref['bodies'] as Map)['straight']);
    final mesh = fitGarment(shape(s), body, lower: false);
    final sk = mesh.skeleton;
    // the shoulder seams sit just outside the joints, level with them
    expect(sk.t[jLS].x, greaterThan(body[jLS].x));
    expect(sk.t[jRS].x, lessThan(body[jRS].x));
    // the flat sleeve pointed sideways; on the body it hangs along the upper arm (mostly down)
    final sleeve = Affine.limb(sk.g[jLS], sk.g[jLE], sk.t[jLS], sk.t[jLE], sk.s);
    final tip = sleeve.apply(const V2(188, 45)), root = sleeve.apply(sk.g[jLS]);
    expect((tip.y - root.y).abs(), greaterThan((tip.x - root.x).abs()));
  });

  test('a strapless top goes across the chest, under the arms, not up at the shoulders', () {
    final body = pts((ref['bodies'] as Map)['straight']);
    final f = BodyFrame(body);
    // a bandeau laid flat: a plain band, wider than tall
    const w = 200, h = 90;
    final a = Uint8List(w * h);
    for (var y = 10; y < 80; y++) {
      a.fillRange(y * w + 20, y * w + 180, 1);
    }
    final m = GarmentMask(w, h, a);
    // where the garment's top edge lands on the body, below the shoulder line, as a share of the torso
    double topAt(FitMesh mesh) {
      final sk = mesh.skeleton;
      final torso = Affine.frame(f.across, f.dn, sk.s, (sk.g[jLS] + sk.g[jRS]) / 2, f.ms);
      return (torso.apply(const V2(100, 10)) - f.ms).dot(f.dn) / f.torso;
    }

    expect(topAt(fitGarment(m, body, lower: false, strapless: true)), closeTo(0.2, 0.01));
    // fitted as any other top, its top edge would sit at the shoulders
    expect(topAt(fitGarment(m, body, lower: false)), lessThan(0.05));
  });

  test('a shirt on a hanger, sleeves hanging against its sides: its body is told from its sleeves, which follow the arms', () {
    final body = pts((ref['bodies'] as Map)['straight']);
    final f = BodyFrame(body);
    const w = 300, h = 320;
    final a = Uint8List(w * h);
    for (var y = 20; y < 300; y++) {
      a.fillRange(y * w + 90, y * w + 210, 1); // the body
      if (y >= 30 && y < 258) {
        a.fillRange(y * w + 60, y * w + 90, 1); // the sleeves, against it
        a.fillRange(y * w + 210, y * w + 240, 1);
      }
    }
    final mesh = fitGarment(GarmentMask(w, h, a), body, lower: false);
    final sk = mesh.skeleton;
    // the body is the part below the cuffs, so the shirt is its own size (not as wide as body
    // and sleeves together)
    expect(sk.bodyR! - sk.bodyL!, closeTo(120, 4));
    // wherever the cuffs end (here three quarters down, among the rows the body is otherwise
    // measured on)
    for (final cuff in [200, 228, 240]) {
      final b = Uint8List(w * h);
      for (var y = 20; y < 300; y++) {
        b.fillRange(y * w + 90, y * w + 210, 1);
        if (y >= 30 && y < cuff) {
          b.fillRange(y * w + 60, y * w + 90, 1);
          b.fillRange(y * w + 210, y * w + 240, 1);
        }
      }
      final k = fitGarment(GarmentMask(w, h, b), body, lower: false).skeleton;
      expect(k.bodyR! - k.bodyL!, closeTo(120, 4), reason: 'cuffs at $cuff');
    }
    // a sash hanging below a tee's hem is not taken for its body
    final t = Uint8List(w * h);
    for (var y = 20; y < 300; y++) {
      if (y < 260) t.fillRange(y * w + 90, y * w + 210, 1);
      if (y >= 30 && y < 90) {
        t.fillRange(y * w + 40, y * w + 90, 1);
        t.fillRange(y * w + 210, y * w + 260, 1);
      }
      if (y >= 260) t.fillRange(y * w + 130, y * w + 170, 1);
    }
    expect(sleevesAlongBody(GarmentMask(w, h, t), 20, 299, 150), isNull);
    expect(sk.s, closeTo(f.shW * 1.24 / 120, 0.02));
    // the sleeves point down, along the arms
    final dir = sk.g[jLE] - sk.g[jLS];
    expect(dir.y, greaterThan(2 * dir.x.abs()));
  });

  test('odd cutouts do not break the fit: a top with nothing in its lower middle, bottoms with an empty waist row', () {
    final body = pts((ref['bodies'] as Map)['straight']);
    // a top whose lower rows are empty in the middle, with a detached speck far below
    const w = 120, h = 200;
    final a = Uint8List(w * h);
    for (var y = 10; y < 100; y++) {
      a.fillRange(y * w + 20, y * w + 100, 1);
    }
    for (var y = 190; y < 195; y++) {
      a.fillRange(y * w + 2, y * w + 6, 1);
    }
    final top = fitGarment(GarmentMask(w, h, a), body, lower: false);
    expect(top.dst.every((v) => v.isFinite), isTrue);
    // bottoms whose top rows are empty at 4% down (a waistband cut off at the sides only)
    final b = Uint8List(w * h);
    for (var y = 20; y < 200; y++) {
      b.fillRange(y * w + 10, y * w + 50, 1);
      b.fillRange(y * w + 70, y * w + 110, 1);
    }
    final bottom = fitGarment(GarmentMask(w, h, b), body, lower: true);
    expect(bottom.dst.every((v) => v.isFinite), isTrue);
  });

  test('a wearer seen side-on (shoulders on top of each other) does not blow the garment up', () {
    final s = (ref['shapes'] as Map)['tee'] as Map<String, dynamic>;
    final body = pts((ref['bodies'] as Map)['straight']);
    final side = pts(ref['wearer']);
    side[jLS] = side[jRS] + const V2(0.5, 0.2);
    side[jLH] = side[jRH] + const V2(0.4, 0.1);
    final mesh = fitGarment(shape(s), body, lower: false, wearer: side);
    var minX = double.infinity, maxX = -double.infinity;
    for (var i = 0; i < mesh.indices.length; i++) {
      final x = mesh.dst[mesh.indices[i] * 2];
      minX = x < minX ? x : minX;
      maxX = x > maxX ? x : maxX;
    }
    final shoulders = (body[jLS] - body[jRS]).len;
    expect(maxX - minX, lessThan(6 * shoulders));
  });

  test('fit adjustments: raise moves the garment up, size grows it about the shoulders, length only below', () {
    final s = (ref['shapes'] as Map)['tee'] as Map<String, dynamic>;
    final body = pts((ref['bodies'] as Map)['straight']);
    (double, double, double) span(FitMesh m) {
      var top = double.infinity, bot = -double.infinity, wide = 0.0;
      var minX = double.infinity, maxX = -double.infinity;
      for (var i = 0; i < m.indices.length; i++) {
        final x = m.dst[m.indices[i] * 2], y = m.dst[m.indices[i] * 2 + 1];
        if (y < top) top = y;
        if (y > bot) bot = y;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
      }
      wide = maxX - minX;
      return (top, bot, wide);
    }

    FitMesh fit(FitAdjust a) {
      final m = fitGarment(shape(s), body, lower: false);
      a.apply(m, body, lower: false);
      return m;
    }

    final (t0, b0, w0) = span(fit(FitAdjust.none));
    final (t1, b1, _) = span(fit(const FitAdjust(up: 3)));
    final torso = ((body[jLH] + body[jRH]) / 2 - (body[jLS] + body[jRS]) / 2).len;
    expect(t1, closeTo(t0 - 0.06 * torso, 0.5));
    expect(b1, closeTo(b0 - 0.06 * torso, 0.5));
    final (_, _, w2) = span(fit(const FitAdjust(size: 2)));
    expect(w2 / w0, closeTo(1.08, 0.01));
    final (t3, b3, w3) = span(fit(const FitAdjust(length: 5)));
    expect(w3, closeTo(w0, 0.5)); // not wider
    expect(b3, greaterThan(b0 + 5)); // longer below the shoulders
    expect(t3, closeTo(t0, 0.5)); // the neckline stays
    // kept as three numbers; anything else reads as no adjustment
    expect(FitAdjust.fromJson(const FitAdjust(up: 1, size: -2, length: 3).toJson()).toString(), '1/-2/3');
    expect(FitAdjust.fromJson('nonsense').isNone, isTrue);
    expect(FitAdjust.fromJson(const [null, 0, 0]).isNone, isTrue);
    expect(FitAdjust.fromJson(const [99, 0, 0]).up, FitAdjust.limit);
    // the sleeve hem moves with the garment: raised, less arm is sleeve; lowered, more
    final reach = [40.0, 40.0];
    expect(const FitAdjust(up: 3).sleeveReach(reach, body)[0], lessThan(40));
    expect(const FitAdjust(up: -3).sleeveReach(reach, body)[0], greaterThan(40));
    expect(const FitAdjust(size: 2).sleeveReach(reach, body)[0], closeTo(43.2, 0.01));
    expect(const FitAdjust(up: 3).sleeveReach(const [0.0, 0.0], body), [0.0, 0.0]); // no sleeve stays none
    expect(const FitAdjust().copyWith(size: 99).size, FitAdjust.limit);
  });

  test('trousers longer than the leg stop at the ankle; shorts stay short', () {
    final body = pts((ref['bodies'] as Map)['straight']);
    double hemY(String name) {
      final s = (ref['shapes'] as Map)[name] as Map<String, dynamic>;
      final mesh = fitGarment(shape(s), body, lower: true);
      var y = 0.0;
      for (var i = 0; i < mesh.indices.length; i++) {
        final v = mesh.dst[mesh.indices[i] * 2 + 1];
        if (v > y) y = v;
      }
      return y;
    }

    expect(hemY('trousers'), inInclusiveRange(body[jLA].y - 45, body[jLA].y + 45));
    expect(hemY('shorts'), lessThan(body[jLK].y + 30));
  });
}
