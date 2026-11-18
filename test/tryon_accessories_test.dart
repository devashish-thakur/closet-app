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
    final p = shoePlacements(
      mask(200, 80, [
        [0, 0, 200, 80],
      ]),
      body,
      floor: 559,
    );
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
    final coiled = beltPlacement(
      mask(100, 90, [
        [0, 0, 100, 90],
      ]),
      body,
    )!;
    expect(coiled.angle, 0);
    expect(coiled.dst.width / coiled.dst.height, closeTo(100 / 90, 0.05));
  });

  test('a hat sits on the head: centred between the ears, its brim above the eyes, wider than the head', () {
    // nose, left ear, right ear, left eye, right eye
    final head = jointsFromList(const <double>[150, 95, 172, 90, 128, 90, 160, 85, 140, 85]);
    final p = hatPlacement(
      mask(300, 150, [
        [0, 100, 300, 150],
        [70, 20, 230, 110],
      ]),
      body,
      head,
    )!;
    expect(p.dst.center.dx, closeTo(150, 2));
    expect(p.dst.bottom, lessThan(85)); // above the eyes
    expect(p.dst.width, greaterThan((head[1] - head[2]).len * 1.25));
    expect(p.angle, 0); // eyes level
    expect(
      hatPlacement(
        mask(10, 10, [
          [0, 0, 10, 10],
        ]),
        body,
        const [],
      ),
      isNull,
    ); // a photo without the head noted
  });

  test('a long scarf hangs from the neck down the front; a folded one sits at the neck', () {
    final f = BodyFrame(body);
    final laidAcross = scarfPlacement(
      mask(400, 60, [
        [0, 0, 400, 60],
      ]),
      body,
    )!;
    expect(laidAcross.angle, closeTo(1.5708, 0.05)); // turned to hang down
    expect(laidAcross.dst.width, closeTo(0.85 * f.torso, 0.5)); // its length (before turning)
    expect(laidAcross.dst.center.dy, greaterThan(f.ms.y)); // below the shoulders
    expect(laidAcross.dst.center.dy, lessThan(f.mh.y));
    final hanging = scarfPlacement(
      mask(60, 400, [
        [0, 0, 60, 400],
      ]),
      body,
    )!;
    expect(hanging.angle.abs(), lessThan(0.05));
    expect(hanging.dst.height, closeTo(0.85 * f.torso, 0.5));
    final folded = scarfPlacement(
      mask(100, 90, [
        [0, 0, 100, 90],
      ]),
      body,
    )!;
    expect(folded.dst.width, closeTo(0.6 * f.shW, 0.5));
  });

  test('a tilted head: the hat stays on it (moved along the tilt, turned with it)', () {
    // eyes 0.4 rad off level, head centred at x 150
    const t = 0.4;
    final eyeL = V2(150 + 10 * math.cos(t), 85 + 10 * math.sin(t)), eyeR = V2(150 - 10 * math.cos(t), 85 - 10 * math.sin(t));
    final earL = V2(150 + 22 * math.cos(t), 90 + 22 * math.sin(t)), earR = V2(150 - 22 * math.cos(t), 90 - 22 * math.sin(t));
    final head = [const V2(150, 95), earL, earR, eyeL, eyeR];
    final p = hatPlacement(
      mask(300, 150, [
        [0, 100, 300, 150],
        [70, 20, 230, 110],
      ]),
      body,
      head,
    )!;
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
    final p = beltPlacement(
      mask(30, 400, [
        [0, 0, 30, 400],
      ]),
      body,
    )!;
    expect(p.dst.height, closeTo(0.95 * f.waistW, 0.5)); // its length, before turning
    expect(p.angle, closeTo(math.pi / 2, 0.05));
  });

  group('jewellery', () {
    // nose, left ear, right ear, left eye, right eye
    final head = jointsFromList(const <double>[150, 95, 172, 90, 128, 90, 160, 85, 140, 85]);
    const headW = 44 * 1.25; // ears 44 apart

    test('a necklace laid out as a U hangs from the sides of the neck onto the chest', () {
      final f = BodyFrame(body);
      final p = jewelPlacements(
        mask(200, 160, [
          [0, 0, 30, 160],
          [170, 0, 200, 160],
          [0, 130, 200, 160],
        ]),
        body,
        null,
      );
      expect(p, hasLength(1));
      expect(p.single.src, const Rect.fromLTRB(0, 0, 200, 160)); // the whole of it
      expect(p.single.dst.center.dx, closeTo(f.ms.x, 0.5));
      expect(p.single.dst.width, closeTo(0.42 * f.shW, 0.5));
      expect(p.single.dst.top, closeTo(f.ms.y - 0.07 * f.torso, 0.5)); // its open top at the neck
      expect(p.single.dst.bottom, lessThan(f.mh.y)); // on the chest
      expect(p.single.angle, 0);
    });

    test('a necklace photographed as a closed ring loses its back (hidden behind the neck)', () {
      final p = jewelPlacements(
        mask(200, 200, [
          [0, 0, 200, 20],
          [0, 180, 200, 200],
          [0, 0, 20, 200],
          [180, 0, 200, 200],
        ]),
        body,
        null,
      );
      expect(p.single.src.top, closeTo(60, 0.5));
      expect(p.single.src.bottom, 200);
    });

    test('a pair of earrings: one at each ear, hanging from the lobe', () {
      final m = mask(200, 120, [
        [10, 0, 50, 120],
        [150, 0, 190, 120],
      ]);
      final p = jewelPlacements(m, body, head);
      expect(p, hasLength(2));
      expect(p.map((x) => x.src.left), [10, 150]); // the photo's left one on the photo's left ear
      expect(p[0].dst.center.dx, closeTo(128 + 0.04 * headW, 0.5)); // a little in from the ear
      expect(p[1].dst.center.dx, closeTo(172 - 0.04 * headW, 0.5));
      expect(p[0].dst.top, closeTo(95 + 0.05 * headW, 0.5)); // below the ear, at the nose tip's height
      // a head bent forward (the nose well below the ears): the lobes are lower too
      final bent = jewelPlacements(m, body, [const V2(150, 102), ...head.skip(1)]);
      expect(bent[0].dst.top, closeTo(102 + 0.05 * headW, 0.5));
      expect(p[0].dst.height, closeTo(0.36 * headW, 0.5)); // a drop earring
      expect(p.every((x) => !x.mirror), isTrue);
      // without the head (an older try-on photo) earrings are not placed
      expect(jewelPlacements(m, body, null), isEmpty);
      // the head turned to the photo's left (the nose out by that ear): that ear is hidden
      final turned = [const V2(125, 95), ...head.skip(1)];
      final one = jewelPlacements(m, body, turned);
      expect(one, hasLength(1));
      expect(one.single.dst.center.dx, greaterThan(150));
    });

    test('one drop earring is used for both ears, mirrored on one; studs are small', () {
      final one = jewelPlacements(
        mask(30, 120, [
          [0, 0, 30, 120],
        ]),
        body,
        head,
      );
      expect(one, hasLength(2));
      expect(one.map((x) => x.mirror), [false, true]);
      final studs = jewelPlacements(
        mask(200, 40, [
          [10, 0, 50, 40],
          [150, 0, 190, 40],
        ]),
        body,
        head,
      );
      expect(studs, hasLength(2));
      expect(studs[0].dst.width, closeTo(0.16 * headW, 0.5));
    });

    test('a necklace set: the necklace at the neck and its earrings at the ears', () {
      final m = mask(400, 200, [
        [100, 0, 130, 180], [270, 0, 300, 180], [100, 150, 300, 180], // the necklace, a U
        [0, 40, 30, 120], [370, 40, 400, 120], // its earrings, either side
      ]);
      final p = jewelPlacements(m, body, head);
      expect(p, hasLength(3));
      final f = BodyFrame(body);
      expect(p[0].src, const Rect.fromLTRB(100, 0, 300, 180));
      expect(p[0].dst.center.dx, closeTo(f.ms.x, 0.5));
      expect(p.skip(1).map((x) => x.src.left), [0, 370]);
      expect(p[1].dst.center.dx, lessThan(150));
      expect(p[2].dst.center.dx, greaterThan(150));
      // said to be a necklace: only the necklace; without the head, only the necklace too
      expect(jewelPlacements(m, body, head, form: 'necklace').single.src.left, 100);
      expect(jewelPlacements(m, body, null), hasLength(1));
    });

    test('one piece: open at the top it is a necklace (a long narrow mala too); hanging from its top an earring', () {
      final mala = jewelPlacements(mask(80, 300, [
        [0, 0, 15, 300], [65, 0, 80, 300], [0, 285, 80, 300],
      ]), body, head);
      expect(mala, hasLength(1));
      expect(mala.single.dst.width, closeTo(0.42 * BodyFrame(body).shW, 0.5));
      // a jhumka: a stud at the top in the middle, a wider bell below
      final jhumka = jewelPlacements(mask(90, 130, [
        [30, 0, 60, 30], [40, 30, 50, 70], [0, 70, 90, 130],
      ]), body, head);
      expect(jhumka, hasLength(2));
      expect(jhumka.map((x) => x.mirror), [false, true]);
      // said to be earrings, a U-shaped piece is still used as earrings
      expect(jewelPlacements(mask(80, 300, [
        [0, 0, 15, 300], [65, 0, 80, 300], [0, 285, 80, 300],
      ]), body, head, form: 'earrings'), hasLength(2));
    });

    test('a necklace on shoulders found swapped (a back view) is not drawn over the face', () {
      final f = BodyFrame(body);
      final back = [...body];
      back[jLS] = body[jRS];
      back[jRS] = body[jLS];
      final p = jewelPlacements(mask(200, 160, [
        [0, 0, 30, 160], [170, 0, 200, 160], [0, 130, 200, 160],
      ]), back, null).single;
      expect(p.angle, 0);
      expect(p.dst.top, closeTo(f.ms.y - 0.07 * f.torso, 0.5));
    });
  });

  group('at the wrist', () {
    final fore = (body[jLW] - body[jLE]).len; // the left forearm (the right one is as long)
    final wristW = 0.21 * fore;

    test('a watch goes on the left wrist, its face out and its strap round the wrist', () {
      // photographed upright: strap above and below the face
      final p = wristPlacements(mask(60, 200, [
        [15, 0, 45, 200],
        [0, 70, 60, 130],
      ]), body, form: 'watch');
      expect(p, hasLength(1));
      final w = p.single;
      expect(w.src, const Rect.fromLTRB(0, 50, 60, 150)); // the face and the start of the strap
      expect((w.dst.center - Offset(body[jLW].x, body[jLW].y)).distance, lessThan(0.1 * fore));
      expect(w.dst.height, closeTo(1.1 * wristW, 0.5)); // its length across the wrist (before turning)
      // turned a quarter from upright, plus the forearm's own slant
      final dir = (body[jLW] - body[jLE]).unit;
      expect(w.angle, closeTo(math.atan2(dir.y, dir.x), 0.01));
    });

    test('a bangle goes on the right wrist as a flat band; a pair, one on each wrist', () {
      final ring = mask(100, 100, [
        [0, 0, 100, 12],
        [0, 88, 100, 100],
        [0, 0, 12, 100],
        [88, 0, 100, 100],
      ]);
      final one = wristPlacements(ring, body, form: 'bracelet').single;
      expect(one.dst.center.dx, lessThan(150)); // the photo's left: the person's right wrist
      expect(one.dst.width, closeTo(1.15 * wristW, 0.5));
      // its front, face on: the middle of the bottom of the ring, a band across the wrist as deep
      // as the ring is thick for its size
      expect(one.src, const Rect.fromLTRB(20, 76, 80, 100));
      final depth = 1.25 * wristW * 12 / 100;
      expect(one.dst.height, closeTo(2 * depth, 0.5));
      final pair = wristPlacements(mask(250, 100, [
        [0, 0, 100, 100],
        [150, 0, 250, 100],
      ]), body, form: 'bracelet');
      expect(pair.where((p) => p.dst.center.dx < 150), isNotEmpty);
      expect(pair.where((p) => p.dst.center.dx > 150), isNotEmpty);
      // a hidden hand gets nothing: one bracelet goes to the other wrist, a watch is not placed
      final moved = wristPlacements(ring, body, form: 'bracelet', shows: (left: true, right: false));
      expect(moved.every((p) => p.dst.center.dx > 150), isTrue);
      expect(wristPlacements(ring, body, form: 'watch', shows: (left: false, right: true)), isEmpty);
      expect(wristPlacements(ring, body, form: 'bracelet', shows: (left: false, right: false)), isEmpty);
      // a chain bracelet laid out straight goes across the wrist
      final chain = wristPlacements(mask(300, 20, [
        [0, 0, 300, 20],
      ]), body, form: 'bracelet');
      expect(chain.single.dst.width, closeTo(1.15 * wristW, 0.5));
    });

    test('a hand shows when there is skin just beyond the wrist', () {
      const w = 300, h = 600;
      final px = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        px.setRange(i * 4, i * 4 + 4, [120, 120, 120, 255]);
      }
      expect(handShows(px, w, h, body, jLE, jLW), isFalse);
      // skin round the left hand (below the left wrist at 205, 285)
      for (var y = 280; y < 320; y++) {
        for (var x = 192; x < 222; x++) {
          px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, [205, 150, 120, 255]);
        }
      }
      expect(handShows(px, w, h, body, jLE, jLW), isTrue);
      expect(handShows(px, w, h, body, jRE, jRW), isFalse);
      // with the face known: the hand must be the face's hue (a beige sleeve is not, though the
      // general rule takes it for skin)
      final head = jointsFromList(const <double>[150, 95, 172, 90, 128, 90, 160, 85, 140, 85]);
      for (var y = 70; y < 110; y++) {
        for (var x = 130; x < 170; x++) {
          px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, [150, 100, 75, 255]); // a darker face
        }
      }
      for (var y = 240; y < 320; y++) {
        for (var x = 185; x < 225; x++) {
          px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, [224, 210, 186, 255]); // a beige sleeve
        }
      }
      expect(handShows(px, w, h, body, jLE, jLW), isTrue);
      expect(handShows(px, w, h, body, jLE, jLW, head), isFalse);
      for (var y = 280; y < 320; y++) {
        for (var x = 192; x < 222; x++) {
          px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, [155, 102, 78, 255]);
        }
      }
      expect(handShows(px, w, h, body, jLE, jLW, head), isTrue);
    });

    test('an anklet goes just above the left ankle; a pair, one on each; trousers to the floor, none', () {
      final shin = (body[jLA] - body[jLK]).len;
      final ring = mask(100, 100, [
        [0, 0, 100, 10],
        [0, 90, 100, 100],
        [0, 0, 10, 100],
        [90, 0, 100, 100],
      ]);
      final one = wristPlacements(ring, body, form: 'anklet');
      expect(one.every((p) => p.dst.center.dx > 150), isTrue); // the person's left: the photo's right
      expect(one.first.dst.center.dy, closeTo(body[jLA].y - 0.1 * shin, 0.1 * shin));
      expect(one.first.dst.width, closeTo(1.15 * 0.17 * shin, 0.5));
      final pair = wristPlacements(mask(250, 100, [
        [0, 0, 100, 100],
        [150, 0, 250, 100],
      ]), body, form: 'anklet');
      expect(pair.where((p) => p.dst.center.dx < 150), isNotEmpty);
      expect(pair.where((p) => p.dst.center.dx > 150), isNotEmpty);
      expect(wristPlacements(ring, body, form: 'anklet', shows: (left: false, right: false)), isEmpty);
    });

    test('an ankle shows when the leg just above it is bare', () {
      const w = 300, h = 600;
      final px = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        px.setRange(i * 4, i * 4 + 4, [40, 50, 90, 255]); // jeans
      }
      expect(ankleShows(px, w, h, body, jLK, jLA), isFalse);
      for (var y = 470; y < 505; y++) {
        for (var x = 160; x < 192; x++) {
          px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, [205, 150, 120, 255]);
        }
      }
      expect(ankleShows(px, w, h, body, jLK, jLA), isTrue);
    });

    test('the band goes on the limb that shows, not just on the joint: its middle and width from the skin across it', () {
      const w = 300, h = 600;
      final px = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        px.setRange(i * 4, i * 4 + 4, [120, 120, 120, 255]);
      }
      // a forearm 16 px wide, a little to the left of where the joints put it
      for (var y = 220; y < 300; y++) {
        for (var x = 190; x < 206; x++) {
          px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, [205, 150, 120, 255]);
        }
      }
      final fit = limbFit(px, w, h, null);
      final found = fit(const V2(204, 280), const V2(1, 0), 14)!;
      expect(found.c.x, closeTo(198, 1));
      expect(found.width, closeTo(16 * 1.15, 1.5));
      // nothing like a limb there: none
      expect(fit(const V2(60, 280), const V2(1, 0), 14), isNull);
      // a watch put by the joints on the left wrist moves onto that forearm
      final p = wristPlacements(mask(60, 200, [
        [15, 0, 45, 200],
        [0, 70, 60, 130],
      ]), body, form: 'watch', fit: fit).single;
      expect(p.dst.center.dx, closeTo(198, 1.5));
    });

    test('review fixes: a wire bangle shows; an open cuff shows its top; covered limbs and a face-only watch', () {
      // a wire bangle 3 px thick on a 300 px ring, alone in its cutout (smaller than the usual
      // smallest piece): placed, at least two pixels deep, from a shallow strip
      final wire = <List<int>>[];
      for (var a = 0; a < 360; a += 1) {
        final x = (150 + 148 * math.cos(a * math.pi / 180)).round(), y = (150 + 148 * math.sin(a * math.pi / 180)).round();
        wire.add([x - 1, y - 1, x + 2, y + 2]);
      }
      final thin = wristPlacements(mask(600, 600, wire), body, form: 'bracelet').single;
      expect(thin.dst.height, greaterThanOrEqualTo(2 * 0.99));
      expect(thin.src.height, lessThan(12));
      // an open cuff with its gap at the bottom: its top, turned over
      final cuff = wristPlacements(mask(100, 100, [
        [0, 0, 100, 12],
        [0, 0, 12, 100],
        [88, 0, 100, 100],
        [0, 88, 35, 100],
        [65, 88, 100, 100],
      ]), body, form: 'bracelet').single;
      expect(cuff.src.top, 0);
      expect(cuff.mirror, isTrue);
      // the new clothes cover the wrist: nothing there
      final ring = mask(100, 100, [
        [0, 0, 100, 12],
        [0, 88, 100, 100],
        [0, 0, 12, 100],
        [88, 0, 100, 100],
      ]);
      expect(wristPlacements(ring, body, form: 'bracelet', covered: (_, _) => true), isEmpty);
      expect(wristPlacements(ring, body, form: 'anklet', covered: (_, _) => true), isEmpty);
      expect(wristPlacements(ring, body, form: 'bracelet', covered: (_, j) => j == jLA), isNotEmpty);
      // a watch photographed face on (no strap above and below): all of it, not half
      final face = wristPlacements(mask(100, 110, [
        [0, 0, 100, 110],
      ]), body, form: 'watch').single;
      expect(face.src, const Rect.fromLTRB(0, 0, 100, 110));
    });

    test('review fix: a skin run that reaches the end of where it looked is another limb, not this one', () {
      const w = 300, h = 600;
      final px = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        px.setRange(i * 4, i * 4 + 4, [120, 120, 120, 255]);
      }
      // a bare thigh starting just beside the (sleeved) wrist and running on past where it looks
      for (var y = 250; y < 320; y++) {
        for (var x = 211; x < 300; x++) {
          px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, [205, 150, 120, 255]);
        }
      }
      expect(limbFit(px, w, h, null)(const V2(205, 280), const V2(1, 0), 14), isNull);
    });

    test('a ring goes on the ring finger of the left hand, its stone showing; without the hands, nowhere', () {
      // the left hand hangs below the left wrist (205, 285): little finger, index, thumb knuckles
      final hands = [const V2(214, 318), const V2(198, 318), const V2(195, 305), const V2(86, 318), const V2(102, 318), const V2(105, 305)];
      // a gold ring with a stone at the top (heavier there)
      final ring = mask(100, 110, [
        [0, 10, 100, 22],
        [0, 98, 100, 110],
        [0, 10, 12, 110],
        [88, 10, 100, 110],
        [35, 0, 65, 30],
      ]);
      final p = ringPlacements(ring, body, hands).single;
      // two thirds of the way from the index knuckle to the little one, a little further down
      expect(p.dst.center.dx, closeTo(198 + 0.67 * 16, 1.5));
      expect(p.dst.center.dy, greaterThan(318));
      expect(p.dst.center.dy, lessThan(330));
      // its top (the stone), turned over
      expect(p.src.top, 0); // (the stone is the top of it)
      expect(p.mirror, isTrue);
      expect(ringPlacements(ring, body, null), isEmpty);
    });
  });
}
