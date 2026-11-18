// Renders try-on pictures from real photos, for looking at (not part of the test suite).
//   TRYON_DATA=<scratch dir> flutter test tool/render/tryon_render_test.dart
// <dir>/bodies/<name>/{rgb.bin,P0..3.bin,F.bin,meta.json}: a body photo with its model outputs and pose;
// <dir>/parity/<photo>/...: cut-out garments (alpha + bbox) and <dir>/parity/wearers.json.
// Writes <dir>/render/<body>__<look>.png.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fitted/engine/engine.dart' show clothesMapOf;
import 'package:fitted/engine/imageops.dart';
import 'package:fitted/engine/pipeline.dart';
import 'package:fitted/models.dart';
import 'package:fitted/tryon/compose.dart' show topLooseness;
import 'package:fitted/tryon/fit.dart' show jointsFromList;
import 'package:fitted/tryon/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

Float32List _f32(String p) {
  final b = File(p).readAsBytesSync();
  return b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4);
}

void main() {
  final dir = Platform.environment['TRYON_DATA'];
  if (dir == null) return;
  final blobs = <String, Uint8List>{};
  Future<Uint8List?> blob(String k) async => blobs[k];
  final wearers = jsonDecode(File('$dir/parity/wearers.json').readAsStringSync()) as Map<String, dynamic>;

  final engineCuts = <String, ExtractResult>{};

  /// A garment cut out of a photo whose model outputs are saved (parity data): PNG + the
  /// wearer's joints in cutout pixels. Cut by today's engine (as the app does), or with
  /// OLD_CUTS=1 the cutouts saved with the data.
  TryPiece garment(String photo, int gi, Category cat, String name, {bool worn = true}) {
    final d = '$dir/parity/$photo';
    final meta = jsonDecode(File('$d/meta.json').readAsStringSync()) as Map<String, dynamic>;
    final w = meta['w'] as int, h = meta['h'] as int;
    var bbox = ((meta['garments'] as List)[gi]['bbox'] as List).cast<int>();
    final rgb = File('$d/rgb.bin').readAsBytesSync();
    Float32List a;
    if (Platform.environment['OLD_CUTS'] == '1') {
      a = _f32('$d/alpha$gi.bin');
    } else {
      final r = engineCuts.putIfAbsent(photo, () {
        final P = List.generate(4, (k) => Float32List.fromList(_f32('$d/P$k.bin')));
        return postProcess(RGBImage(w, h, rgb), P, Float32List.fromList(_f32('$d/F.bin')));
      });
      final g = r.garments[gi];
      bbox = g.bbox!;
      a = g.alpha!;
    }
    final bw = bbox[2] - bbox[0], bh = bbox[3] - bbox[1];
    final out = im.Image(width: bw, height: bh, numChannels: 4);
    for (var y = 0; y < bh; y++) {
      for (var x = 0; x < bw; x++) {
        final s = ((y + bbox[1]) * w + x + bbox[0]) * 3;
        out.setPixelRgba(x, y, rgb[s], rgb[s + 1], rgb[s + 2], (a[y * bw + x] * 255).round().clamp(0, 255));
      }
    }
    final key = '$photo#$gi';
    blobs[key] = im.encodePng(out);
    List<double>? joints;
    final wj = wearers[photo];
    if (worn && wj != null) {
      final j = (wj['joints'] as List).cast<num>();
      joints = [for (var k = 0; k < j.length; k += 2) ...[j[k] - bbox[0].toDouble(), j[k + 1] - bbox[1].toDouble()]];
    }
    return TryPiece(name: name, image: key, category: cat, joints: joints, w: bw, h: bh);
  }

  /// A body photo: kept as JPEG + its clothes map, like the app does at capture.
  TryOnBody body(String name, {bool clothes = true}) {
    final d = '$dir/bodies/$name';
    final meta = jsonDecode(File('$d/meta.json').readAsStringSync()) as Map<String, dynamic>;
    final w = meta['w'] as int, h = meta['h'] as int;
    final rgb = File('$d/rgb.bin').readAsBytesSync();
    blobs['$name.jpg'] = im.encodeJpg(im.Image.fromBytes(width: w, height: h, bytes: rgb.buffer, numChannels: 3), quality: 92);
    String? key;
    if (clothes) {
      final img = RGBImage(w, h, rgb);
      final P = List.generate(4, (k) => Float32List.fromList(_f32('$d/P$k.bin')));
      final F = Float32List.fromList(_f32('$d/F.bin'));
      final r = postProcess(img, P, F);
      final map = clothesMapOf(r, F);
      // ignore: avoid_print
      print('$name: garments ${r.garments.map((g) => '${g.label} ${g.bbox}').toList()}');
      // ignore: avoid_print
      print('$name: top looseness ${topLooseness(w, h, map, jointsFromList((meta['joints'] as List).map((e) => (e as num).toDouble()).toList()))}');
      key = '$name-clothes.png';
      blobs[key] = im.encodePng(im.Image.fromBytes(width: w, height: h, bytes: map.buffer, numChannels: 4));
      File('$dir/render/$name-clothes.png').writeAsBytesSync(blobs[key]!);
    }
    return TryOnBody(
      '$name.jpg',
      w,
      h,
      (meta['joints'] as List).map((e) => (e as num).toDouble()).toList(),
      clothes: key,
      head: (meta['head'] as List?)?.map((e) => (e as num).toDouble()).toList(),
      hands: (meta['hands'] as List?)?.map((e) => (e as num).toDouble()).toList(),
    );
  }

  test('render', () async {
    final tee = garment('09166_00.jpg', 0, Category.top, 'Tee', worn: false);
    final chinos = garment('051988_1.jpg', 0, Category.bottom, 'Chinos', worn: false);
    final floral = garment('051517_1.jpg', 0, Category.bottom, 'Printed trousers', worn: false);
    final blouse = garment('049940_1.jpg', 0, Category.top, 'Blouse', worn: false);
    final polo = garment('polo.png', 0, Category.top, 'Polo');
    final jacket = garment('Jensen.jpeg', 0, Category.outer, 'Jacket');
    final mesh = garment('01008_00.jpg', 0, Category.top, 'Mesh top');
    final skirt = garment('01008_00.jpg', 1, Category.bottom, 'Skirt');
    // drawn test pictures (the photos here have no usable shoe or bag)
    blobs['sneaker.png'] = File('$dir/tryon/sneaker.png').readAsBytesSync();
    blobs['tote.png'] = File('$dir/tryon/tote.png').readAsBytesSync();
    // a cami crop top (thin straps) and the same with its straps cut off: a strapless bandeau
    blobs['cami.png'] = File('$dir/tryon/cami.png').readAsBytesSync();
    blobs['tube.png'] = File('$dir/tryon/tube.png').readAsBytesSync();
    // a long-sleeve shirt on a hanger, its sleeves hanging against its sides (drawn, in a real fabric)
    blobs['hanger.png'] = File('$dir/tryon/hanger.png').readAsBytesSync();
    // real product photos: a long-sleeve tee and a 3/4-sleeve blouse, sleeves hanging against their sides
    blobs['longtee.png'] = File('$dir/tryon/longtee.png').readAsBytesSync();
    blobs['blouse34.png'] = File('$dir/tryon/blouse34.png').readAsBytesSync();
    final longtee = TryPiece(name: 'Long-sleeve tee', image: 'longtee.png', category: Category.top, style: 'long sleeve');
    final blouse34 = TryPiece(name: 'Blouse', image: 'blouse34.png', category: Category.top, style: 'blouse');
    final hanger = TryPiece(name: 'Shirt', image: 'hanger.png', category: Category.top, style: 'shirt');
    final cami = TryPiece(name: 'Cami', image: 'cami.png', category: Category.top, style: 'tank');
    final tube = TryPiece(name: 'Bandeau', image: 'tube.png', category: Category.top, style: 'tube top');
    final sneaker = TryPiece(name: 'Sneakers', image: 'sneaker.png', category: Category.shoes, style: 'sneakers');
    final tote = TryPiece(name: 'Tote', image: 'tote.png', category: Category.accessory, style: 'bag');
    blobs['belt.png'] = File('$dir/tryon/belt.png').readAsBytesSync();
    final belt = TryPiece(name: 'Belt', image: 'belt.png', category: Category.accessory, style: 'belt');
    blobs['hat.png'] = File('$dir/tryon/hat.png').readAsBytesSync();
    final hat = TryPiece(name: 'Hat', image: 'hat.png', category: Category.accessory, style: 'hat');
    blobs['scarf.png'] = File('$dir/tryon/scarf.png').readAsBytesSync();
    final scarf = TryPiece(name: 'Scarf', image: 'scarf.png', category: Category.accessory, style: 'scarf');
    blobs['necklace.png'] = File('$dir/tryon/necklace.png').readAsBytesSync();
    final necklace = TryPiece(name: 'Necklace', image: 'necklace.png', category: Category.accessory, style: 'jewellery');
    blobs['earrings.png'] = File('$dir/tryon/earrings.png').readAsBytesSync();
    final earrings = TryPiece(name: 'Earrings', image: 'earrings.png', category: Category.accessory, style: 'jewellery');
    blobs['watch.png'] = File('$dir/tryon/watch.png').readAsBytesSync();
    final watch = TryPiece(name: 'Watch', image: 'watch.png', category: Category.accessory, style: 'watch');
    blobs['bangle.png'] = File('$dir/tryon/bangle.png').readAsBytesSync();
    final bangle = TryPiece(name: 'Bangle', image: 'bangle.png', category: Category.accessory, style: 'bracelet');
    blobs['anklet.png'] = File('$dir/tryon/anklet.png').readAsBytesSync();
    final anklet = TryPiece(name: 'Anklet', image: 'anklet.png', category: Category.accessory, style: 'anklet');
    blobs['ring.png'] = File('$dir/tryon/ring.png').readAsBytesSync();
    final ring = TryPiece(name: 'Ring', image: 'ring.png', category: Category.accessory, style: 'ring');
    final raised = TryPiece(name: 'Polo', image: polo.image, category: Category.top, joints: polo.joints, w: polo.w, h: polo.h, adjust: const FitAdjust(up: 3, size: 2, length: -3));
    final looks = {
      'polo_adjusted': [raised],
      'cami': [cami],
      'hanger': [hanger],
      'longtee': [longtee],
      'blouse34': [blouse34],
      'hanger_chinos': [hanger, chinos, sneaker],
      'tube': [tube],
      'tube_chinos': [tube, chinos, sneaker],
      'polo_chinos_shoes_bag': [polo, chinos, sneaker, tote],
      'mesh_skirt_shoes': [mesh, skirt, sneaker],
      'blouse_floral_belt': [blouse, floral, belt, sneaker],
      'polo_chinos_hat': [polo, chinos, hat, sneaker],
      'tee_jacket_scarf': [tee, chinos, jacket, scarf, hat, sneaker],
      'blouse_jewellery': [blouse, floral, necklace, earrings, sneaker],
      'tee_wrist': [tee, chinos, watch, bangle, sneaker],
      'anklet': [tee, anklet, bangle, watch],
      'ring': [tee, ring],
      'tee': [tee],
      'blouse': [blouse],
      'polo': [polo],
      'polo_chinos': [polo, chinos],
      'tee_chinos_jacket': [tee, chinos, jacket],
      'mesh_skirt': [mesh, skirt],
      'blouse_floral': [blouse, floral],
    };
    final only = Platform.environment['LOOKS']?.split(',');
    Directory('$dir/render').createSync(recursive: true);
    for (final b in (Platform.environment['BODIES'] ?? 'man').split(',')) {
      final withMap = body(b), without = body(b, clothes: false);
      for (final e in looks.entries) {
        if (only != null && !only.contains(e.key)) continue;
        for (final (tag, bd) in [('new', withMap), if (Platform.environment['BEFORE'] == '1') ('plain', without)]) {
          final sw = Stopwatch()..start();
          final scene = await buildTryOn(bd, e.value, blob, plain: Platform.environment['PLAIN'] == '1' && tag == 'new');
          File('$dir/render/${b}__${e.key}__$tag.png').writeAsBytesSync(await scene.png());
          // ignore: avoid_print
          print('$b ${e.key} $tag ${sw.elapsedMilliseconds} ms${scene.ownTopShows ? ' (own top shows)' : ''}');
          scene.dispose();
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
