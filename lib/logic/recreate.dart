// "Recreate it with your closet": for each piece of a look (from a picture or a shop link), the
// piece you own that comes closest — same kind, nearest colour, matching pattern and style.
import 'dart:math' as math;

import '../engine/colors.dart' show hexToLab;
import '../models.dart';

class LookMatch {
  final LookPiece piece;
  final Item? item; // your closest piece, if any is close enough
  final double distance; // 0 = the same colour and kind; bigger = further
  LookMatch(this.piece, this.item, this.distance);

  /// In words, for the screen.
  String get how {
    if (item == null) return 'Nothing like it yet';
    if (distance < 10) return 'You have this';
    if (distance < 20) return 'Very close';
    return 'Similar';
  }
}

/// Bottoms that do the same job: trousers-like, or skirt, or shorts.
String _shape(String? style) => switch (style) {
  'skirt' => 'skirt',
  'shorts' => 'shorts',
  _ => 'legs',
};

double _labDistance(List<double> a, List<double> b) {
  if (a.length < 3 || b.length < 3) return 60;
  final l = a[0] - b[0], x = a[1] - b[1], y = a[2] - b[2];
  // lightness differences matter a little less than hue ones for clothes (a darker navy is still navy)
  return math.sqrt(0.6 * l * l + x * x + y * y);
}

/// How far [item] is from [p]; null when it is not the same kind of thing at all.
double? lookDistance(LookPiece p, Item item) {
  final sameKind = item.category == p.category || (p.category == Category.outer && item.category == Category.top && item.style == 'shirt');
  if (!sameKind) return null;
  if (p.category == Category.bottom && _shape(item.style) != _shape(p.style)) return null;
  if (p.colours.isEmpty || item.colours.isEmpty) return 40;
  var d = _labDistance(p.colours.first.lab, item.colours.first.lab);
  if (p.patterned != item.patterned) d += 15;
  if (p.style != null && item.style != null && p.style != item.style) d += 6;
  return d;
}

/// The closest piece you own for each piece of [look] (each of your pieces used once, closest
/// pairs first). Pieces made from this look itself do not count.
List<LookMatch> recreateLook(SavedLook look, List<Item> items, {double maxDistance = 32}) {
  final own = {for (final p in look.pieces) ?p.itemId};
  final candidates = <(int, Item, double)>[];
  for (var k = 0; k < look.pieces.length; k++) {
    for (final it in items) {
      if (own.contains(it.id) || it.arriving || it.image == null && it.colours.isEmpty) continue;
      final d = lookDistance(look.pieces[k], it);
      if (d != null && d <= maxDistance) candidates.add((k, it, d));
    }
  }
  candidates.sort((a, b) => a.$3.compareTo(b.$3));
  final chosen = <int, (Item, double)>{};
  final used = <String>{};
  for (final (k, it, d) in candidates) {
    if (chosen.containsKey(k) || used.contains(it.id)) continue;
    chosen[k] = (it, d);
    used.add(it.id);
  }
  return [
    for (var k = 0; k < look.pieces.length; k++) LookMatch(look.pieces[k], chosen[k]?.$1, chosen[k]?.$2 ?? double.infinity),
  ];
}

/// The shop's closest product to a look's piece you do not have: same kind, nearest colour
/// (only within [maxDistance]).
Product? closestProduct(LookPiece p, List<Product> products, {double maxDistance = 30}) {
  if (p.colours.isEmpty) return null;
  Product? best;
  var bestD = maxDistance;
  for (final pr in products) {
    final sameKind = pr.category == p.category || (p.category == Category.outer && pr.category == Category.top && pr.style == 'shirt');
    if (!sameKind) continue;
    if (p.category == Category.bottom && _shape(pr.style) != _shape(p.style)) continue;
    var d = _labDistance(p.colours.first.lab, hexToLab(pr.colourHex));
    if (p.style != null && pr.style != p.style) d += 6;
    if (d < bestD) {
      bestD = d;
      best = pr;
    }
  }
  return best;
}
