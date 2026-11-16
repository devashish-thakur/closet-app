import 'dart:convert';
import 'dart:io';

import 'package:fitted/engine/colors.dart';
import 'package:fitted/logic/outfits.dart';
import 'package:fitted/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('outfit engine stays fast with a 300-piece closet', () async {
    final cat = Catalog.fromJson(jsonDecode(await File('assets/catalog.json').readAsString()) as Map<String, dynamic>);
    final pieces = [
      for (var i = 0; i < 300; i++)
        itemPiece(
          Item(
            id: 'i$i',
            createdAt: i,
            name: 'Piece $i',
            category: Category.values[i % 5],
            colours: [colourInfoOf(colourOf(name: palette[i % palette.length].name, hex: palette[i % palette.length].hex))],
            occasions: [occasionsAll[i % occasionsAll.length]],
          ),
          i % 40,
        ),
    ];
    const ctx = OutfitContext(temp: 18, rain: 0, occasion: 'Office');
    var sw = Stopwatch()..start();
    generate(pieces, ctx);
    final gen = sw.elapsedMilliseconds;
    sw = Stopwatch()..start();
    buildLooks(pieces, cat.products, ctx, ['Office', 'Weekend']);
    final looks = sw.elapsedMilliseconds;
    sw = Stopwatch()..start();
    planTrip(pieces, ctx, 7);
    final trip = sw.elapsedMilliseconds;
    sw = Stopwatch()..start();
    planWeek(pieces, List.filled(7, ctx));
    final week = sw.elapsedMilliseconds;
    sw = Stopwatch()..start();
    outfitsWith(pieces[3], pieces, ctx, 12);
    final withOne = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('generate ${gen}ms, buildLooks ${looks}ms, trip ${trip}ms, week ${week}ms, outfitsWith ${withOne}ms');
    expect(gen + week + withOne, lessThan(6000)); // generous: test machines vary
  });
}
