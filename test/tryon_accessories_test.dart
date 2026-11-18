import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fitted/tryon/accessories.dart';
import 'package:fitted/tryon/fit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Offset, Rect;

/// A standing person in a 300x600 photo (shoulders, elbows, wrists, hips, knees, ankles).
final body = jointsFromList(const <double>[185, 150, 115, 150, 200, 220, 100, 220, 205, 285, 95, 285, 172, 290, 128, 290, 175, 400, 125, 400, 176, 505, 124, 505]);

GarmentMask mask(int w, int h, List<List<int>> rects) {
  final a = Uint8List(w * h);
  for (final r in rects) {
    for (var y = r[1]; y < r[3]; y++) {
      a.fillRange(y * w + r[0], y * w + r[2], 1);
    }
  }
  return GarmentMask(w, h, a);
}

void main() {
  const shin = 105.0; // knee to ankle on the body above

  test('a side-view shoe goes on both feet, toes outward, soles on the floor', () {
    // a side view, toe to the right (lower at the right end)
    final m = mask(200, 80, [
      [0, 10, 120, 80],
      [120, 40, 200, 80],
    ]);
    final p = shoePlacements(m, body);
    expect(p, hasLength(2));
    // the photo's left foot (the person's right) gets the shoe flipped (toe to the left, outward)
    expect(p[0].mirror, isTrue);
    expect(p[1].mirror, isFalse);
    expect(p[0].dst.center.dx, lessThan(p[1].dst.center.dx));
    // on one floor, below the ankles, a foreshortened size from the shin
    expect(p[0].dst.bottom, p[1].dst.bottom);
    expect(p[0].dst.bottom, closeTo(505 + 0.27 * shin, 0.5));
    expect(p[0].dst.width, closeTo(0.56 * shin, 0.5));
  });

  test('a pair photo: each foot its own shoe; feet too close together are moved apart', () {
    final m = mask(240, 100, [
      [0, 20, 100, 100],
      [140, 20, 240, 100],
    ]);
    final close = [...body];
    close[jLA] = V2(close[jRA].x + 10, close[jRA].y);
    final p = shoePlacements(m, close);
    expect(p.map((x) => x.src.left), [0, 140]);
    expect(p.every((x) => !x.mirror), isTrue);
    expect(p[1].dst.center.dx - p[0].dst.center.dx, greaterThanOrEqualTo(0.62 * shin - 0.5));
  });

  test('the floor from the person outline: the lowest part of the person under the ankles', () {
    const w = 300, h = 600;
    final clothes = Uint8List(w * h * 4);
    void person(int x0, int y0, int x1, int y1) {
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          clothes[(y * w + x) * 4 + 2] = 255;
        }
      }
    }

    person(110, 100, 190, 560); // feet reach down to row 559
    expect(floorOf(w, h, clothes, body), 559);
    // a floor lower than the ankles suggest is used for the shoes
    final p = shoePlacements(mask(200, 80, [
      [0, 0, 200, 80],
    ]), body, floor: 559);
    expect(p.first.dst.bottom, 559);
  });

  test('a bag hangs from the hand further from the body, at a size from the torso', () {
    final m = mask(100, 120, [
      [0, 30, 100, 120],
      [30, 0, 40, 30],
      [60, 0, 70, 30],
    ]);
    final out = [...body];
    out[jLW] = V2(260, 300); // the person's left hand held away from the body
    final p = bagPlacement(m, out)!;
    expect(p.dst.center.dx, greaterThan(230));
    expect(p.dst.top, greaterThan(290));
    // the whole bag (with its handles), about half the torso tall
    expect(p.src, const Rect.fromLTRB(0, 0, 100, 120));
    final torso = ((body[jLH] + body[jRH]) / 2 - (body[jLS] + body[jRS]) / 2).len;
    expect(p.dst.height, closeTo(0.5 * torso, 1));
  });

  test('a belt laid out straight goes round the waist, along the hip line', () {
    final m = mask(400, 30, [
      [0, 0, 400, 30],
    ]);
    final tilted = [...body];
    tilted[jLH] = V2(tilted[jLH].x, tilted[jLH].y + 10); // hips not level
    final p = beltPlacement(m, tilted)!;
    final f = BodyFrame(tilted);
    expect(p.dst.width, closeTo(0.95 * f.waistW, 0.5));
    expect(p.dst.center.dy, lessThan((tilted[jLH].y + tilted[jRH].y) / 2)); // a little above the hip joints
    expect(p.angle, greaterThan(0)); // turned with the hips
    // a coiled belt (about as tall as wide) is shown as it is, smaller, not stretched
    final coiled = beltPlacement(mask(100, 90, [
      [0, 0, 100, 90],
    ]), body)!;
    expect(coiled.angle, 0);
    expect(coiled.dst.width / coiled.dst.height, closeTo(100 / 90, 0.05));
  });

  test('a hat sits on the head: centred between the ears, its brim above the eyes, wider than the head', () {
    // nose, left ear, right ear, left eye, right eye
    final head = jointsFromList(const <double>[150, 95, 172, 90, 128, 90, 160, 85, 140, 85]);
    final p = hatPlacement(mask(300, 150, [
      [0, 100, 300, 150],
      [70, 20, 230, 110],
    ]), body, head)!;
    expect(p.dst.center.dx, closeTo(150, 2));
    expect(p.dst.bottom, lessThan(85)); // above the eyes
    expect(p.dst.width, greaterThan((head[1] - head[2]).len * 1.25));
    expect(p.angle, 0); // eyes level
    expect(hatPlacement(mask(10, 10, [
      [0, 0, 10, 10],
    ]), body, const []), isNull); // a photo without the head noted
  });

  test('a long scarf hangs from the neck down the front; a folded one sits at the neck', () {
    final f = BodyFrame(body);
    final laidAcross = scarfPlacement(mask(400, 60, [
      [0, 0, 400, 60],
    ]), body)!;
    expect(laidAcross.angle, closeTo(1.5708, 0.05)); // turned to hang down
    expect(laidAcross.dst.width, closeTo(0.85 * f.torso, 0.5)); // its length (before turning)
    expect(laidAcross.dst.center.dy, greaterThan(f.ms.y)); // below the shoulders
    expect(laidAcross.dst.center.dy, lessThan(f.mh.y));
    final hanging = scarfPlacement(mask(60, 400, [
      [0, 0, 60, 400],
    ]), body)!;
    expect(hanging.angle.abs(), lessThan(0.05));
    expect(hanging.dst.height, closeTo(0.85 * f.torso, 0.5));
    final folded = scarfPlacement(mask(100, 90, [
      [0, 0, 100, 90],
    ]), body)!;
    expect(folded.dst.width, closeTo(0.6 * f.shW, 0.5));
  });

  test('a tilted head: the hat stays on it (moved along the tilt, turned with it)', () {
    // eyes 0.4 rad off level, head centred at x 150
    const t = 0.4;
    final eyeL = V2(150 + 10 * math.cos(t), 85 + 10 * math.sin(t)), eyeR = V2(150 - 10 * math.cos(t), 85 - 10 * math.sin(t));
    final earL = V2(150 + 22 * math.cos(t), 90 + 22 * math.sin(t)), earR = V2(150 - 22 * math.cos(t), 90 - 22 * math.sin(t));
    final head = [const V2(150, 95), earL, earR, eyeL, eyeR];
    final p = hatPlacement(mask(300, 150, [
      [0, 100, 300, 150],
      [70, 20, 230, 110],
    ]), body, head)!;
    expect(p.angle, closeTo(t, 0.01));
    // the hat's middle is up the head's own axis from the eyes: to the right of the eyes when the
    // head leans that way, not straight up
    final k = (p.dst.center - const Offset(150, 85)).distance;
    final dir = (p.dst.center - const Offset(150, 85)) / k;
    expect(dir.dx, closeTo(math.sin(t), 0.08));
    expect(dir.dy, closeTo(-math.cos(t), 0.08));
  });

  test('a belt photographed upright is turned to go round the waist too', () {
    final f = BodyFrame(body);
    final p = beltPlacement(mask(30, 400, [
      [0, 0, 30, 400],
    ]), body)!;
    expect(p.dst.height, closeTo(0.95 * f.waistW, 0.5)); // its length, before turning
    expect(p.angle, closeTo(math.pi / 2, 0.05));
  });
}
