import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fitted/engine/imageops.dart';
import 'package:fitted/tryon/fit.dart';
import 'package:fitted/tryon/pose.dart';
import 'package:flutter_test/flutter_test.dart';

/// A standing person, facing the camera, in a 600x1200 photo.
BodyPose standing({double dx = 0, double scale = 1, void Function(List<V2> j)? change}) {
  V2 p(double x, double y) => V2(300 + (x - 300) * scale + dx, 600 + (y - 600) * scale);
  final j = [p(370, 300), p(230, 300), p(395, 440), p(205, 440), p(410, 570), p(190, 570), p(345, 580), p(255, 580), p(350, 800), p(250, 800), p(352, 1010), p(248, 1010)];
  change?.call(j);
  return BodyPose(j, List.filled(12, 0.95), 0.99, 600, 1200);
}

void main() {
  test('the crop is the asked-for square of the photo, black outside it', () {
    final img = RGBImage(100, 50, Uint8List(100 * 50 * 3)..fillRange(0, 100 * 50 * 3, 255));
    final crop = poseCrop(img, 50, 25, 100); // the whole width; the photo is only half as tall
    double at(int x, int y) => crop[(y * 256 + x) * 3];
    expect(at(128, 128), closeTo(1, 1e-6));
    expect(at(128, 20), 0); // above the photo
    expect(at(128, 240), 0); // below it
    expect(at(10, 128), closeTo(1, 1e-6));
  });

  test('looks again around the body it found, until that square settles', () async {
    final img = RGBImage(400, 800, Uint8List(400 * 800 * 3));
    final squares = <double>[];
    // a fake network: whatever it is shown, the body's hips are at (200, 500) and it reaches 250 px
    Future<(Float32List, double)> net(Float32List input) async {
      squares.add(input.length.toDouble());
      final out = Float32List(195);
      return (out, 0.9);
    }

    // with nothing found (all zeros: no reach) it stops after one look and reports the person score
    final none = await estimatePose(img, net);
    expect(squares, hasLength(1));
    expect(none, isNotNull);

    var looks = 0;
    double cx = 200, cy = 400, side = 800;
    Future<(Float32List, double)> tracking(Float32List input) async {
      looks++;
      final out = Float32List(195);
      // points in input pixels for the square this look used
      double ix(double x) => (x - cx) * 256 / side + 128;
      double iy(double y) => (y - cy) * 256 / side + 128;
      out[33 * 5] = ix(200);
      out[33 * 5 + 1] = iy(500);
      out[34 * 5] = ix(200);
      out[34 * 5 + 1] = iy(250);
      out[11 * 5] = ix(260);
      out[11 * 5 + 1] = iy(300);
      for (var k = 0; k < 39; k++) {
        out[k * 5 + 3] = 4;
        out[k * 5 + 4] = 4;
      }
      // the next look centres on the hips with side 2 * 250 * 1.25
      cx = 200;
      cy = 500;
      side = 625;
      return (out, 0.97);
    }

    final pose = await estimatePose(img, tracking);
    expect(looks, 2); // the whole photo, then the square around the body (which then stays put)
    expect(pose!.joints[jLS].x, closeTo(260, 0.01));
    expect(pose.joints[jLS].y, closeTo(300, 0.01));
    expect(pose.seen[jLS], greaterThan(0.9));
    expect(pose.score, closeTo(0.97, 1e-6));
  });

  test('no person: nothing comes back', () async {
    final img = RGBImage(64, 64, Uint8List(64 * 64 * 3));
    expect(await estimatePose(img, (_) async => (Float32List(195), 0.05)), isNull);
  });

  test('a good try-on pose passes; each thing wrong gets its own plain instruction', () {
    expect(tryOnPoseProblem(standing()), isNull);
    expect(tryOnPoseProblem(null), contains('No one found'));
    // too close: the feet are cut off
    expect(tryOnPoseProblem(standing(scale: 1.5)), contains('feet'));
    // too far
    expect(tryOnPoseProblem(standing(scale: 0.3)), contains('closer'));
    // turned sideways: shoulders nearly on top of each other
    expect(tryOnPoseProblem(standing(change: (j) => j[jLS] = V2(j[jRS].x + 40, j[jLS].y))), contains('face the camera'));
    // back to the camera
    expect(
      tryOnPoseProblem(
        standing(
          change: (j) {
            final l = j[jLS];
            j[jLS] = j[jRS];
            j[jRS] = l;
          },
        ),
      ),
      contains('face the camera'),
    );
    // an arm up
    expect(tryOnPoseProblem(standing(change: (j) => j[jLW] = V2(j[jLW].x, 200))), contains('Lower your arms'));
    // hands in front of the body
    expect(tryOnPoseProblem(standing(change: (j) => j[jLW] = V2(300, 570))), contains('away from your sides'));
    // the one pose garments are fitted for: anything else is refused, each with its fix
    expect(tryOnPoseProblem(standing(change: (j) => j[jLE] = V2(470, 430))), contains('arms straight')); // an elbow bent out
    expect(tryOnPoseProblem(standing(change: (j) => j[jLW] = V2(560, 470))), anyOf(contains('arms straight'), contains('Lower your arms'))); // an arm held out
    expect(
      tryOnPoseProblem(
        standing(
          change: (j) {
            for (final k in [jLS, jRS, jLE, jRE, jLW, jRW]) {
              j[k] = V2(j[k].x + 80, j[k].y);
            }
          },
        ),
      ),
      contains('not leaning'),
    );
    expect(tryOnPoseProblem(standing(change: (j) => j[jLH] = V2(j[jLH].x, j[jLH].y + 60))), contains('both feet'));
    // hips tipped about 18° against the shoulders: the weight is on one leg; about 9° is the
    // roughness of the hips' points, and passes
    expect(tryOnPoseProblem(standing(change: (j) => j[jLH] = V2(j[jLH].x, j[jLH].y + 30))), contains('both feet'));
    expect(tryOnPoseProblem(standing(change: (j) => j[jLH] = V2(j[jLH].x, j[jLH].y + 15))), isNull);
    // the same good pose with the phone held tilted (the whole picture turned 8 degrees) still passes
    expect(
      tryOnPoseProblem(
        standing(
          change: (j) {
            const a = 8 * 3.14159 / 180;
            for (var k = 0; k < j.length; k++) {
              final d = j[k] - const V2(300, 600);
              j[k] = V2(300 + d.x * math.cos(a) - d.y * math.sin(a), 600 + d.x * math.sin(a) + d.y * math.cos(a));
            }
          },
        ),
      ),
      isNull,
    );
    expect(tryOnPoseProblem(standing(change: (j) => j[jLK] = V2(j[jLK].x + 70, j[jLK].y))), contains('legs straight')); // a knee bent
    expect(
      tryOnPoseProblem(
        standing(
          change: (j) {
            j[jLA] = V2(305, 1010);
            j[jRA] = V2(295, 1010);
            j[jLK] = V2(320, 800);
            j[jRK] = V2(280, 800);
          },
        ),
      ),
      anyOf(contains('feet a little apart'), contains('legs straight')),
    );
  });

  test('the kept photo is cropped to the person: head to feet with room, never past the photo', () {
    // a small person in the middle of a wide photo
    final p = standing(scale: 0.5);
    final (x, y, w, h) = bodyBox(1600, 1200, [for (final j in p.joints) V2(j.x + 500, j.y)]);
    expect(x, greaterThan(500));
    expect(x + w, lessThan(1100));
    expect(y, lessThan(p.joints[jLS].y - 100)); // room for the head
    expect(y + h, greaterThan(p.joints[jLA].y)); // the feet
    expect(w / h, closeTo(0.5, 0.06));
    // a person filling the photo: the box stays inside it
    final (x2, y2, w2, h2) = bodyBox(600, 1200, standing().joints);
    expect([x2 >= 0, y2 >= 0, x2 + w2 <= 600, y2 + h2 <= 1200], everyElement(isTrue));
  });

  test('a pose survives being saved and read back', () {
    final p = standing();
    final q = BodyPose.fromJson(p.toJson())!;
    expect(q.joints[jRA].y, p.joints[jRA].y);
    expect(q.w, 600);
    expect(BodyPose.fromJson({'joints': [1, 2]}), isNull);
  });
}
