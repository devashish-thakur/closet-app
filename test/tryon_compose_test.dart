import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fitted/tryon/compose.dart';
import 'package:fitted/tryon/fit.dart';
import 'package:flutter_test/flutter_test.dart';

const w = 300, h = 600;

/// A standing person (x, y pairs: shoulders, elbows, wrists, hips, knees, ankles), arms at the sides.
final joints = <double>[185, 150, 115, 150, 200, 220, 100, 220, 205, 285, 95, 285, 172, 290, 128, 290, 175, 400, 125, 400, 176, 505, 124, 505];

Uint8List canvas(int r, int g, int b, [int a = 255]) {
  final px = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    px[i * 4] = r;
    px[i * 4 + 1] = g;
    px[i * 4 + 2] = b;
    px[i * 4 + 3] = a;
  }
  return px;
}

void rect(Uint8List px, int x0, int y0, int x1, int y1, List<int> c) {
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      px.setRange((y * w + x) * 4, (y * w + x) * 4 + 4, c);
    }
  }
}

List<int> at(Uint8List px, int x, int y) => px.sublist((y * w + x) * 4, (y * w + x) * 4 + 3);

void main() {
  const skin = [205, 150, 120, 255], navy = [30, 40, 80, 255], red = [200, 30, 30, 255], cream = [235, 225, 205, 255];

  test('a thin sliver of the old top beside a new top is covered with the new top\'s fabric; a wide one is left', () {
    final photo = canvas(120, 120, 120);
    final clothes = canvas(0, 0, 0);
    // old red top from x 100 to 200 (rows 150-290); only 104..196 gets a new navy top
    rect(photo, 100, 150, 200, 290, red);
    rect(clothes, 100, 150, 200, 290, [255, 0, 255, 255]);
    final top = canvas(0, 0, 0, 0);
    rect(top, 104, 150, 196, 290, navy);
    final out = composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(top, kindTop, sleeve: [60, 60])]));
    // the 4 px of red at each side are now navy-ish (shading aside)
    expect(at(out, 101, 200)[0], lessThan(90));
    expect(at(out, 198, 200)[0], lessThan(90));
    // a much wider old top: its far part stays as it was
    final wide = canvas(120, 120, 120);
    rect(wide, 40, 150, 260, 290, red);
    final wideClothes = canvas(0, 0, 0);
    rect(wideClothes, 40, 150, 260, 290, [255, 0, 255, 255]);
    final out2 = composeTryOn(ComposeJob(w, h, wide, wideClothes, joints, [ComposeLayer(top, kindTop, sleeve: [60, 60])]));
    expect(at(out2, 45, 200)[0], greaterThan(150));
  });

  test('a thin sliver along a slanted garment edge is covered too (not taken for a stray streak)', () {
    for (final slope in [0.5, 1.0, 1.5]) {
      final photo = canvas(120, 120, 120), clothes = canvas(0, 0, 0), top = canvas(0, 0, 0, 0);
      for (var y = 150; y < 290; y++) {
        // the new top's left edge leans out as it goes down; the old red top shows 3 px beyond it
        final edge = (140 - math.max(0, y - 200) * slope).round();
        rect(top, edge, y, 200, y + 1, navy);
        rect(photo, edge - 3, y, 200, y + 1, red);
        rect(clothes, edge - 3, y, 200, y + 1, [255, 0, 255, 255]);
      }
      final out = composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(top, kindTop, sleeve: [60, 60])]));
      var stillRed = 0;
      for (var y = 200; y < 280; y++) {
        for (var x = 60; x < 200; x++) {
          final c = at(out, x, y);
          if (c[0] > 150 && c[1] < 80) stillRed++;
        }
      }
      expect(stillRed, lessThan(20), reason: 'slope $slope');
    }
  });

  test('a short new sleeve over a long old one: the arm below it is bare (skin colour), not the old sleeve', () {
    final photo = canvas(120, 120, 120), clothes = canvas(0, 0, 0);
    // the person (matte), an old red long-sleeved top, bare hands and a face showing skin
    rect(clothes, 60, 20, 240, 560, [0, 0, 255, 255]);
    rect(photo, 120, 40, 180, 140, skin); // face
    rect(photo, 90, 140, 210, 300, red);
    rect(clothes, 90, 140, 210, 300, [255, 0, 255, 255]);
    for (final (ex, ey, wx, wy) in [(200, 220, 205, 285), (100, 220, 95, 285)]) {
      // old sleeves down the arms to the wrist, hands below
      for (var t = 0.0; t <= 1.0; t += 0.01) {
        final x = (ex + (wx - ex) * t).round(), y = (ey + (wy - ey) * t).round();
        rect(photo, x - 8, y - 4, x + 8, y + 4, red);
        rect(clothes, x - 8, y - 4, x + 8, y + 4, [255, 0, 255, 255]);
      }
      rect(photo, wx - 7, wy + 2, wx + 7, wy + 30, skin);
    }
    final top = canvas(0, 0, 0, 0);
    rect(top, 110, 140, 190, 300, navy);
    final out = composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(top, kindTop, sleeve: [40, 40])]));
    final forearm = at(out, 203, 255);
    expect(forearm[0], greaterThan(150)); // skin-like, not red: red would have little green
    expect(forearm[1], greaterThan(90));
  });

  test('an old top a little longer than the new one is covered by the new hem; a much longer one is left', () {
    for (final (oldHem, covered) in [(310, true), (380, false)]) {
      final photo = canvas(120, 120, 120), clothes = canvas(0, 0, 0), top = canvas(0, 0, 0, 0);
      rect(photo, 100, 150, 200, oldHem, red);
      rect(clothes, 100, 150, 200, oldHem, [255, 0, 255, 255]);
      rect(top, 100, 150, 200, 290, navy);
      final out = composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(top, kindTop, sleeve: [60, 60])]));
      final below = at(out, 150, 300);
      expect(below[0] < 100, covered, reason: 'old hem at $oldHem: $below');
    }
  });

  group('bare arms', () {
    const white = [240, 240, 240, 255], dark = [25, 25, 40, 255];
    // an old long-sleeved top (plain dark or striped), face and hands showing skin; the new top
    // [x0..x1] wide
    Uint8List build({bool striped = false, bool hair = false, int x0 = 110, int x1 = 190}) {
      final photo = canvas(120, 120, 120), clothes = canvas(0, 0, 0);
      rect(clothes, 60, 20, 240, 560, [0, 0, 255, 255]);
      if (hair) rect(photo, 100, 20, 200, 140, [110, 75, 50, 255]); // brown hair around the face
      rect(photo, 130, 50, 170, 130, skin); // face
      rect(photo, 90, 140, 210, 300, striped ? white : dark);
      rect(clothes, 90, 140, 210, 300, [255, 0, 255, 255]);
      for (final (ex, ey, wx, wy) in [(200, 220, 205, 285), (100, 220, 95, 285)]) {
        for (var t = 0.0; t <= 1.0; t += 0.01) {
          final x = (ex + (wx - ex) * t).round(), y = (ey + (wy - ey) * t).round();
          for (var yy = y - 4; yy < y + 4; yy++) {
            rect(photo, x - 8, yy, x + 8, yy + 1, striped ? ((yy ~/ 4).isEven ? white : dark) : dark);
          }
          rect(clothes, x - 8, y - 4, x + 8, y + 4, [255, 0, 255, 255]);
        }
        rect(photo, wx - 7, wy + 2, wx + 7, wy + 30, skin);
      }
      final top = canvas(0, 0, 0, 0);
      rect(top, x0, 140, x1, 300, navy);
      return composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(top, kindTop, sleeve: [40, 40])]));
    }

    test('a striped old sleeve does not print its stripes on the skin', () {
      final out = build(striped: true);
      final reds = [for (var y = 244; y < 268; y++) at(out, 203, y)[0]];
      expect(reds.reduce(math.max) - reds.reduce(math.min), lessThan(25));
      expect(reds.every((r) => r < 255), isTrue);
    });

    test('the skin colour comes from the hands and face, not the hair around it', () {
      final out = build(hair: true);
      final c = at(out, 203, 255);
      // the hands' and face's skin (205,150,120), not the hair (110,75,50)
      expect(c[0], greaterThan(150));
    });

    test('with a new top as wide as the old one, the forearm is still bare (not the new fabric)', () {
      for (final (x0, x1) in [(100, 200), (104, 196)]) {
        final c = at(build(x0: x0, x1: x1), 205, 255);
        expect(c[0], greaterThan(130), reason: 'top $x0..$x1: $c');
      }
    });
  });

  test('under new shoes the old feet go, on a plain floor; on a patterned floor they stay', () {
    for (final patterned in [false, true]) {
      final photo = canvas(150, 140, 130), clothes = canvas(0, 0, 0);
      if (patterned) {
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            if ((x ~/ 6 + y ~/ 6).isEven) rect(photo, x, y, x + 1, y + 1, [60, 60, 60, 255]);
          }
        }
      }
      // the person down to the floor (row 560): red old shoes from row 510
      rect(clothes, 110, 100, 190, 560, [0, 0, 255, 255]);
      rect(photo, 110, 510, 190, 560, red);
      final shoes = canvas(0, 0, 0, 0);
      rect(shoes, 95, 525, 150, 560, navy);
      rect(shoes, 150, 525, 205, 560, navy);
      final out = composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(shoes, kindShoes)]));
      final above = at(out, 130, 518); // old shoe above the new one
      expect(above[0] > 140 && above[1] < 80, patterned, reason: 'patterned $patterned: $above');
      expect(at(out, 120, 540)[2], greaterThan(60)); // the new shoe
    }
  });

  test('old feet: one foot forward (ankles at different heights) keeps its bare shin; plain mode shows no floor patch', () {
    final js = [...joints];
    js[jRA * 2 + 1] = 480; // the person's right ankle 25 px higher than the left (505)
    final photo = canvas(150, 140, 130), clothes = canvas(0, 0, 0);
    rect(clothes, 110, 100, 190, 560, [0, 0, 255, 255]);
    rect(photo, 110, 300, 190, 512, skin); // bare legs down to the ankles
    rect(photo, 110, 512, 190, 560, red); // old shoes
    final shoes = canvas(0, 0, 0, 0);
    rect(shoes, 95, 525, 150, 560, navy);
    rect(shoes, 150, 525, 205, 560, navy);
    final out = composeTryOn(ComposeJob(w, h, photo, clothes, js, [ComposeLayer(shoes, kindShoes)]));
    // the left leg (photo right, ankle at 505) above its own ankle: still skin
    expect(at(out, 170, 495)[0], greaterThan(180));
    // the old shoe above the new one: floor now
    expect(at(out, 170, 518)[1], greaterThan(100));
    final plain = composeTryOn(ComposeJob(w, h, photo, clothes, js, [ComposeLayer(shoes, kindShoes)], plain: true));
    final c = at(plain, 170, 518);
    expect((c[0] - c[1]).abs(), lessThan(10)); // studio grey, not a patch of the room's floor
  });

  test('the space between trouser legs stays open', () {
    final photo = canvas(120, 120, 120);
    final clothes = canvas(0, 0, 0);
    // old jeans as one block over both legs
    rect(photo, 110, 290, 190, 510, [60, 80, 140, 255]);
    rect(clothes, 110, 290, 190, 510, [0, 255, 255, 255]);
    final trousers = canvas(0, 0, 0, 0);
    rect(trousers, 110, 290, 190, 330, cream); // waist
    rect(trousers, 110, 330, 145, 510, cream); // right leg
    rect(trousers, 155, 330, 190, 510, cream); // left leg
    final out = composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(trousers, kindBottom)]));
    // between the legs, well below the crotch, the old jeans still show (blue), not new fabric
    final gap = at(out, 150, 450);
    expect(gap[2], greaterThan(gap[0] + 40));
  });

  test('hands come in front of trousers; a bare forearm in front of a short-sleeved top, not a long sleeve', () {
    final photo = canvas(120, 120, 120);
    // skin along both arms (elbow to below the wrist)
    for (final (ex, ey, wx, wy) in [(200, 220, 205, 285), (100, 220, 95, 285)]) {
      for (var t = 0.0; t <= 1.5; t += 0.01) {
        final x = (ex + (wx - ex) * t).round(), y = (ey + (wy - ey) * t).round();
        rect(photo, x - 6, y - 4, x + 6, y + 4, skin);
      }
    }
    final top = canvas(0, 0, 0, 0);
    rect(top, 80, 140, 220, 300, navy); // covers the arms too
    final shortSleeve = composeTryOn(ComposeJob(w, h, photo, null, joints, [ComposeLayer(top, kindTop, sleeve: [40, 40])]));
    expect(at(shortSleeve, 203, 255)[0], greaterThan(170)); // forearm in front (skin, in a little shadow)
    final longSleeve = composeTryOn(ComposeJob(w, h, photo, null, joints, [ComposeLayer(top, kindTop, sleeve: [200, 200])]));
    expect(at(longSleeve, 203, 255)[0], lessThan(60)); // the sleeve covers it
    final trousers = canvas(0, 0, 0, 0);
    rect(trousers, 80, 280, 220, 510, cream);
    final hands = composeTryOn(ComposeJob(w, h, photo, null, joints, [ComposeLayer(trousers, kindBottom)]));
    expect(at(hands, 207, 305)[0], greaterThan(170)); // the hand, below the wrist
  });

  test('a bangle on a bare forearm stays in front of it (the arm is not drawn over it)', () {
    final photo = canvas(120, 120, 120);
    for (final (ex, ey, wx, wy) in [(200, 220, 205, 285), (100, 220, 95, 285)]) {
      for (var t = 0.0; t <= 1.5; t += 0.01) {
        final x = (ex + (wx - ex) * t).round(), y = (ey + (wy - ey) * t).round();
        rect(photo, x - 6, y - 4, x + 6, y + 4, skin);
      }
    }
    final top = canvas(0, 0, 0, 0);
    rect(top, 80, 140, 220, 300, navy);
    final bangle = canvas(0, 0, 0, 0);
    rect(bangle, 196, 276, 212, 282, [230, 190, 60, 255]); // gold, across the left wrist
    final out = composeTryOn(ComposeJob(w, h, photo, null, joints, [ComposeLayer(top, kindTop, sleeve: [40, 40]), ComposeLayer(bangle, kindWrist)]));
    final c = at(out, 204, 279);
    expect(c[2], lessThan(110)); // gold, not skin (skin has more blue)
    expect(c[0], greaterThan(200));
    expect(at(out, 203, 255)[0], greaterThan(170)); // the forearm above it is still in front of the top
  });

  test('under a jacket, a top shows only inside the jacket\'s outline and below it', () {
    final photo = canvas(120, 120, 120);
    final tee = canvas(0, 0, 0, 0), jacket = canvas(0, 0, 0, 0);
    rect(tee, 90, 150, 210, 320, [250, 250, 250, 255]);
    rect(jacket, 105, 150, 140, 290, [20, 20, 20, 255]); // an open jacket: two front panels
    rect(jacket, 160, 150, 195, 290, [20, 20, 20, 255]);
    final out = composeTryOn(
      ComposeJob(w, h, photo, null, joints, [ComposeLayer(tee, kindTop, sleeve: [40, 40]), ComposeLayer(jacket, kindOuter, sleeve: [150, 150])]),
    );
    expect(at(out, 150, 220)[0], greaterThan(200)); // the open front shows the tee
    expect(at(out, 95, 220)[0], closeTo(120, 25)); // beside the jacket: no tee
    expect(at(out, 150, 305)[0], greaterThan(200)); // below the jacket's hem: the tee
  });

  test('arms that came with a worn garment are taken out; a two-colour garment is left alone', () {
    const gw = 200, gh = 260;
    Uint8List garment() => Uint8List(gw * gh * 4);
    void put(Uint8List px, int x0, int y0, int x1, int y1, List<int> c) {
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          px.setRange((y * gw + x) * 4, (y * gw + x) * 4 + 4, c);
        }
      }
    }

    // wearer: shoulders (140, 30) / (60, 30), elbows (150, 120) / (50, 120), wrists (152, 190) / (48, 190)
    final wearer = jointsFromList([140, 30, 60, 30, 150, 120, 50, 120, 152, 190, 48, 190, 125, 200, 75, 200, 125, 300, 75, 300, 125, 400, 75, 400]);
    // a navy polo with short sleeves, and the wearer's bare forearm (skin) cut out with it on one side
    final polo = garment();
    put(polo, 60, 20, 140, 230, navy);
    put(polo, 40, 20, 60, 90, navy);
    put(polo, 140, 20, 160, 90, navy);
    put(polo, 141, 90, 159, 215, skin);
    final cleared = clearWornArms(polo, gw, gh, wearer);
    expect(cleared, greaterThan(1500));
    expect(polo[(150 * gw + 150) * 4 + 3], 0); // the forearm is gone
    expect(polo[(150 * gw + 100) * 4 + 3], 255); // the polo is not
    expect(polo[(60 * gw + 150) * 4 + 3], 255); // nor its sleeve
    // the same, with the forearm only faintly in the cutout (half clear): also taken out
    final faint = garment();
    put(faint, 60, 20, 140, 230, navy);
    put(faint, 40, 20, 60, 90, navy);
    put(faint, 140, 20, 160, 90, navy);
    put(faint, 141, 90, 159, 215, [205, 150, 120, 90]);
    expect(clearWornArms(faint, gw, gh, wearer), greaterThan(1500));
    expect(faint[(150 * gw + 150) * 4 + 3], 0);
    expect(faint[(150 * gw + 100) * 4 + 3], 255);
    // an open cardigan over a pink tee: two colours, both the garment's own
    final cardigan = garment();
    put(cardigan, 40, 20, 160, 230, [30, 60, 70, 255]);
    put(cardigan, 85, 20, 115, 230, [190, 120, 140, 255]);
    put(cardigan, 30, 20, 60, 200, [30, 60, 70, 255]);
    put(cardigan, 140, 20, 170, 200, [30, 60, 70, 255]);
    final before = Uint8List.fromList(cardigan);
    expect(clearWornArms(cardigan, gw, gh, wearer), 0);
    expect(cardigan, before);
  });

  test('plain background: the person and the clothes stay, the room and someone beside them go', () {
    final photo = canvas(90, 120, 60); // a green room
    final clothes = canvas(0, 0, 0);
    // the person: matte over the body; someone else standing to the side, also in the matte
    rect(clothes, 110, 60, 190, 520, [0, 0, 255, 255]);
    rect(clothes, 250, 200, 290, 520, [0, 0, 255, 255]);
    rect(photo, 110, 60, 190, 520, skin);
    final top = canvas(0, 0, 0, 0);
    rect(top, 100, 140, 200, 300, navy);
    final out = composeTryOn(ComposeJob(w, h, photo, clothes, joints, [ComposeLayer(top, kindTop, sleeve: [60, 60])], plain: true));
    expect(at(out, 150, 200)[2], greaterThan(at(out, 150, 200)[0])); // the new top
    expect(at(out, 150, 380)[0], greaterThan(150)); // the person's legs (skin here)
    final room = at(out, 20, 100), beside = at(out, 270, 300);
    for (final c in [room, beside]) {
      // studio grey, not the green room or the other person
      expect((c[0] - c[1]).abs(), lessThan(8));
      expect(c[0], greaterThan(200));
    }
    // without knowing where the person is, nothing is replaced
    final unknown = composeTryOn(ComposeJob(w, h, photo, null, joints, [ComposeLayer(top, kindTop)], plain: true));
    expect(at(unknown, 20, 100), [90, 120, 60]);
  });

  test('how loose the photo\'s top is: a fitted tee about 1.2 shoulders wide, a big hoodie much more', () {
    final f = BodyFrame(jointsFromList(joints));
    double? measure(double widthInShoulders) {
      final clothes = canvas(0, 0, 0);
      final half = (widthInShoulders * f.shW / 2).round();
      rect(clothes, 150 - half, 150, 150 + half, 290, [255, 0, 255, 255]);
      return topLooseness(w, h, clothes, jointsFromList(joints));
    }

    expect(measure(1.2), closeTo(1.2, 0.05));
    expect(measure(1.9)! > 1.6, isTrue);
    expect(topLooseness(w, h, canvas(0, 0, 0), jointsFromList(joints)), isNull); // no top
  });

  test('light and shade on the body: darker where the old clothes were in shadow', () {
    final photo = canvas(120, 120, 120);
    final clothes = canvas(0, 0, 0);
    // an old top, lit on the left, in shadow on the right
    for (var y = 150; y < 290; y++) {
      for (var x = 100; x < 200; x++) {
        final v = x < 150 ? 200 : 90;
        rect(photo, x, y, x + 1, y + 1, [v, v, v, 255]);
        rect(clothes, x, y, x + 1, y + 1, [255, 0, 255, 255]);
      }
    }
    final s = bodyShading(w, h, photo, clothes);
    expect(s[220 * w + 115], greaterThan(1.1));
    expect(s[220 * w + 185], lessThan(0.9));
    expect(s[20 * w + 20], 1); // away from the body: unchanged
    expect(s.every((v) => v >= 0.5 && v <= 1.4 && !v.isNaN), isTrue);
    // a white top over dark trousers, evenly lit: no light or shade read into it
    final even = canvas(120, 120, 120), evenClothes = canvas(0, 0, 0);
    rect(even, 100, 150, 200, 290, [235, 235, 235, 255]);
    rect(evenClothes, 100, 150, 200, 290, [255, 0, 255, 255]);
    rect(even, 105, 290, 195, 500, [40, 40, 60, 255]);
    rect(evenClothes, 105, 290, 195, 500, [0, 255, 255, 255]);
    final e = bodyShading(w, h, even, evenClothes);
    expect(e[220 * w + 150], closeTo(1, 0.05));
    expect(e[420 * w + 150], closeTo(1, 0.05));
    expect(math.max(1, 0), 1);
  });

  test('a new top that leaves a wide part of the body bare where the old top shows: noted, not painted over', () {
    // the person's own red tee over the torso (shoulders 150 to hips 290)
    final photo = canvas(120, 120, 120), clothes = canvas(0, 0, 0);
    rect(photo, 108, 140, 192, 290, red);
    rect(clothes, 108, 140, 192, 290, [255, 0, 255, 255]);
    ComposeJob job(List<ComposeLayer> layers) => ComposeJob(w, h, photo, clothes, joints, layers);
    // a strapless top across the chest only: the tee shows above it
    final band = canvas(0, 0, 0, 0);
    rect(band, 106, 185, 194, 240, navy);
    final strapless = job([ComposeLayer(band, kindTop)]);
    final out = composeTryOn(strapless);
    expect(strapless.ownTopShows, isTrue);
    expect(at(out, 150, 165), [200, 30, 30]); // (left as it was: one skin colour over it looks painted on)
    // a top over all of it: nothing to say
    final tee = canvas(0, 0, 0, 0);
    rect(tee, 104, 136, 196, 292, navy);
    final covered = job([ComposeLayer(tee, kindTop, sleeve: [60, 60])]);
    composeTryOn(covered);
    expect(covered.ownTopShows, isFalse);
    // an open jacket over the person's own top is meant to show it
    final jacket = canvas(0, 0, 0, 0);
    rect(jacket, 104, 136, 125, 292, navy);
    rect(jacket, 175, 136, 196, 292, navy);
    final open = job([ComposeLayer(jacket, kindOuter, sleeve: [60, 60])]);
    composeTryOn(open);
    expect(open.ownTopShows, isFalse);
    // and the note comes back from a background run too
    expect(composeTryOnNoting(job([ComposeLayer(band, kindTop)])).$2, isTrue);
  });
}
