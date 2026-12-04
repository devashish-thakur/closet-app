// Outfit engine: rule-based (no AI model). Every pick comes with the reasons behind it.
import 'dart:math' as math;

import '../engine/colors.dart';
import '../engine/imageops.dart' show rgbToLab;
import '../models.dart';

class Colour {
  final String name, hex;
  final List<double> lab;
  final bool neutral;
  const Colour(this.name, this.hex, this.lab, this.neutral);
}

class Piece {
  final String key; // item id or 'p:' + product id
  final bool owned;
  final Item? item;
  final Product? product;
  final Category category;
  final String? style;
  final String name;
  final Colour colour;
  final int warmth;
  final List<String> occasions;
  final int? lastWorn; // days since worn (owned only)
  final bool neverWorn; // owned but not worn yet (lastWorn is then a stand-in for the score)
  final bool patterned;
  final List<String> seasons;
  Piece({
    required this.key,
    required this.owned,
    this.item,
    this.product,
    required this.category,
    this.style,
    required this.name,
    required this.colour,
    required this.warmth,
    required this.occasions,
    this.lastWorn,
    this.neverWorn = false,
    this.patterned = false,
    this.seasons = const [],
  });

  /// The name without its leading colour ("Denim top" is a blue top, not denim) plus the style.
  late final String _words = () {
    var n = name.toLowerCase();
    final c = colour.name.toLowerCase();
    if (n.startsWith('$c ')) n = n.substring(c.length + 1);
    return '$n ${style ?? ''}'.toLowerCase();
  }();

  /// Worked out once per piece (outfit scoring looks at them for every combination).
  late final bool denim =
      category != Category.shoes &&
      (_words.contains('denim') ||
          _words.contains('jean') ||
          // a jacket or bottoms in the denim colour almost always is denim; a blue top is not
          ((category == Category.outer || category == Category.bottom) && colour.name == 'Denim'));
  late final bool shorts = _words.contains('shorts');
  late final bool rainShy = _words.contains('suede') || _words.contains('canvas');
}

enum Relation { neutral, accent, tonal, analogous, complementary, clash }

/// Short names of the colour rules, for chips and pills.
const relationLabel = {
  Relation.neutral: 'Neutral pair',
  Relation.accent: 'One accent colour',
  Relation.tonal: 'Tonal',
  Relation.analogous: 'Neighbouring colours',
  Relation.complementary: 'Bold opposites',
  Relation.clash: 'Colours clash',
};

class Reason {
  final String key; // colour | weather | occasion | rotation
  final String title, text;
  const Reason(this.key, this.title, this.text);
}

class Layers {
  final Piece base;
  final Piece? outer;
  final String? skippedOuter;
  const Layers(this.base, this.outer, this.skippedOuter);
}

class ScoredOutfit {
  final List<Piece> pieces;
  final double score;
  final Relation relation;
  final double contrast; // 0 subtle .. 1 bold
  final List<Reason> reasons;
  final Layers layers;

  /// Part scores (0..1) behind [score]: colour 45%, weather 25%, occasion 15%, rotation 15%.
  final Map<String, double> parts;
  ScoredOutfit(this.pieces, this.score, this.relation, this.contrast, this.reasons, this.layers, [this.parts = const {}]);
  String reason(String key) => reasons.firstWhere((r) => r.key == key).text;
}

class OutfitContext {
  final double temp, rain;
  final String occasion;
  final Map<String, int> votes;
  const OutfitContext({required this.temp, required this.rain, required this.occasion, this.votes = const {}});
  OutfitContext copyWith({double? temp, double? rain, String? occasion}) =>
      OutfitContext(temp: temp ?? this.temp, rain: rain ?? this.rain, occasion: occasion ?? this.occasion, votes: votes);
}

final Map<String, NamedColour> _paletteByName = {for (final p in palette) p.name.toLowerCase(): p};

Colour colourOf({required String name, required String hex, List<double>? lab, bool? neutral}) {
  final named = _paletteByName[name.toLowerCase()];
  return Colour(name, hex, lab ?? hexToLab(hex), neutral ?? named?.neutral ?? true);
}

Colour colourOfInfo(ColourInfo? c) {
  if (c == null) return Colour('Grey', '#8c8f96', rgbToLab(140, 143, 150), true);
  return colourOf(name: c.name, hex: c.hex, lab: c.lab, neutral: c.neutral);
}

Piece itemPiece(Item it, [int? daysSinceWorn, bool neverWorn = false]) => Piece(
  key: it.id,
  owned: true,
  item: it,
  category: it.category,
  style: it.style,
  name: it.name,
  colour: colourOfInfo(it.colours.isEmpty ? null : it.colours.first),
  warmth: it.warmth == 0 ? 1 : it.warmth,
  occasions: it.occasions,
  lastWorn: daysSinceWorn,
  neverWorn: neverWorn,
  patterned: it.patterned,
  seasons: it.seasons,
);

Piece productPiece(Product p) => Piece(
  key: 'p:${p.id}',
  owned: false,
  product: p,
  category: p.category,
  style: p.style,
  name: p.title,
  colour: colourOf(name: p.colourName, hex: p.colourHex),
  warmth: p.warmth,
  occasions: p.occasions,
);

double _hue(Colour c) => math.atan2(c.lab[2], c.lab[1]) * 180 / math.pi;
double _chroma(Colour c) => math.sqrt(c.lab[1] * c.lab[1] + c.lab[2] * c.lab[2]);
String _lower(String s) => s.toLowerCase();

/// "trousers", "white sneakers", "jeans" read as plural ("they are", "their"); "dress" does not.
bool isPluralName(String name) {
  final w = name.trim().toLowerCase().split(RegExp(r'\s+')).last;
  return w.length > 3 && w.endsWith('s') && !w.endsWith('ss') && !w.endsWith('us') && !w.endsWith('is');
}

String _is(String name) => isPluralName(name) ? 'are' : 'is';

class Relate {
  final Relation relation;
  final double score, contrast;
  final String text;
  const Relate(this.relation, this.score, this.contrast, this.text);
}

/// [relate] without building the sentence (hot loops).
(Relation, double) relateFast(Colour a, Colour b) {
  if (a.name == b.name) return (Relation.tonal, a.neutral ? 0.78 : 0.72);
  if (a.neutral && b.neutral) {
    final contrast = math.min(1.0, (a.lab[0] - b.lab[0]).abs() / 70);
    return (Relation.neutral, contrast < 0.3 ? 0.86 : (contrast > 0.6 ? 0.88 : 0.9));
  }
  if (a.neutral != b.neutral) return (Relation.accent, 0.95);
  var d = (_hue(a) - _hue(b)).abs();
  if (d > 180) d = 360 - d;
  if (_chroma(a) < 12 || _chroma(b) < 12 || d < 40) return (Relation.analogous, 0.8);
  return d > 150 ? (Relation.complementary, 0.7) : (Relation.clash, 0.25);
}

double relateScore(Colour a, Colour b) => relateFast(a, b).$2;

/// The number [scoreOutfit] gives, without the reasons (for comparing many candidates).
double quickScore(List<Piece> pieces, OutfitContext ctx) {
  Piece? base, bottom, outer, shoes;
  for (final p in pieces) {
    switch (p.category) {
      case Category.top || Category.dress:
        base ??= p;
      case Category.bottom:
        bottom ??= p;
      case Category.outer:
        outer ??= p;
      case Category.shoes:
        shoes ??= p;
      case Category.accessory:
        break;
    }
  }
  final b = base!;
  final (rel, mainScore) = bottom != null ? relateFast(b.colour, bottom.colour) : (b.colour.neutral ? Relation.neutral : Relation.accent, 0.85);
  var colourScore = mainScore;
  if (shoes != null) {
    final s1 = relateScore(shoes.colour, b.colour), s2 = bottom != null ? relateScore(shoes.colour, bottom.colour) : s1;
    colourScore = 0.8 * colourScore + 0.2 * math.min(s1, s2);
  }
  if (outer != null) colourScore = 0.85 * colourScore + 0.15 * relateScore(outer.colour, b.colour);
  var prints = 0;
  for (final p in pieces) {
    if (p.patterned && p.category != Category.shoes) prints++;
  }
  if (prints >= 2) colourScore -= patternClash;
  if (mixedDenim(pieces) != null) colourScore -= denimClash;
  colourScore = (colourScore + 0.04 * (ctx.votes[rel.name] ?? 0).clamp(-3, 3)).clamp(0.0, 1.0);
  final need = neededWarmth(ctx.temp);
  final have = math.max(b.warmth, bottom != null ? 1 : 0) + (outer?.warmth ?? 0);
  final weatherScore = math.max(
    0.0,
    1 - 0.35 * (have - need).abs() - 0.2 * math.min(2, offSeason(pieces, ctx).length) - (coldLegs(bottom, ctx) ? 0.25 : 0) - (rainShy(shoes, ctx) ? 0.2 : 0),
  );
  var occSum = 0.0, occN = 0;
  var rotSum = 0.0, rotN = 0;
  for (final p in pieces) {
    if (p.category != Category.shoes) {
      occSum += p.occasions.isEmpty ? 0.6 : (p.occasions.contains(ctx.occasion) ? 1.0 : 0.2);
      occN++;
    }
    if (p.owned && p.lastWorn != null) {
      rotSum += math.min(1.0, p.lastWorn! / 7);
      rotN++;
    }
  }
  final occScore = occN == 0 ? 0.6 : occSum / occN;
  final rotScore = rotN == 0 ? 0.7 : math.min(1.0, rotSum / rotN);
  return 0.45 * colourScore + 0.25 * weatherScore + 0.15 * occScore + 0.15 * rotScore;
}

Relate relate(Colour a, Colour b) {
  final contrast = math.min(1.0, (a.lab[0] - b.lab[0]).abs() / 70);
  final A = a.name, B = _lower(b.name);
  if (a.name == b.name) {
    return a.neutral
        ? Relate(Relation.tonal, 0.78, contrast, 'All ${_lower(A)} — one colour, head to toe')
        : Relate(Relation.tonal, 0.72, contrast, 'Tonal ${_lower(A)} — confident, one colour');
  }
  if (a.neutral && b.neutral) {
    if (contrast < 0.3) return Relate(Relation.neutral, 0.86, contrast, '$A and $B — a calm, low-contrast pair');
    if (contrast > 0.6) return Relate(Relation.neutral, 0.88, contrast, '$A and $B — crisp, high contrast');
    return Relate(Relation.neutral, 0.9, contrast, '$A and $B — easy neutrals that always work');
  }
  if (a.neutral != b.neutral) {
    final acc = a.neutral ? b : a, neu = a.neutral ? a : b;
    return Relate(Relation.accent, 0.95, contrast, '${acc.name} stands out against ${_lower(neu.name)}');
  }
  var d = (_hue(a) - _hue(b)).abs();
  if (d > 180) d = 360 - d;
  if (_chroma(a) < 12 || _chroma(b) < 12 || d < 40) return Relate(Relation.analogous, 0.8, contrast, '$A and $B sit side by side on the colour wheel');
  if (d > 150) return Relate(Relation.complementary, 0.7, contrast, '$A and $B are opposites — bold on purpose');
  return Relate(Relation.clash, 0.25, contrast, '$A and $B compete for attention');
}

/// Colour-score penalty when two patterned pieces are worn together.
const patternClash = 0.15;

/// Shorts on a cool day.
bool coldLegs(Piece? bottom, OutfitContext ctx) => bottom != null && ctx.temp < 16 && bottom.shorts;

/// Suede (or canvas) shoes on a rainy day.
bool rainShy(Piece? shoes, OutfitContext ctx) => shoes != null && ctx.rain > 0.5 && shoes.rainShy;

/// Colour-score penalty for denim on denim in two different washes.
const denimClash = 0.1;

/// The denim pieces when two or more come in different washes (colours), else null.
List<Piece>? mixedDenim(List<Piece> pieces) {
  final d = pieces.where((p) => p.denim).toList();
  return d.length >= 2 && d.map((p) => p.colour.name).toSet().length > 1 ? d : null;
}

/// Season from the weather: rain → monsoon, warm → summer, cool → winter (in between: any).
String? seasonFor(OutfitContext ctx) => ctx.rain > 0.5 ? 'Monsoon' : (ctx.temp >= 24 ? 'Summer' : (ctx.temp < 16 ? 'Winter' : null));

/// Pieces tagged for other seasons than today's (untagged and all-year pieces always fit).
List<Piece> offSeason(List<Piece> pieces, OutfitContext ctx) {
  final now = seasonFor(ctx);
  if (now == null) return const [];
  return [
    for (final p in pieces)
      if (p.seasons.isNotEmpty && !p.seasons.contains('All year') && !p.seasons.contains(now)) p,
  ];
}

int neededWarmth(double temp) => temp >= 20 ? 1 : (temp >= 14 ? 2 : 3);

Piece? _find(List<Piece> ps, bool Function(Piece p) f) {
  for (final p in ps) {
    if (f(p)) return p;
  }
  return null;
}

ScoredOutfit scoreOutfit(List<Piece> pieces, OutfitContext ctx) {
  final base = _find(pieces, (p) => p.category == Category.top || p.category == Category.dress)!;
  final bottom = _find(pieces, (p) => p.category == Category.bottom);
  final outer = _find(pieces, (p) => p.category == Category.outer);
  final shoes = _find(pieces, (p) => p.category == Category.shoes);
  final reasons = <Reason>[];
  // ---- colour
  final main = bottom != null
      ? relate(base.colour, bottom.colour)
      : Relate(
          base.colour.neutral ? Relation.neutral : Relation.accent,
          0.85,
          0.3,
          'A ${_lower(base.colour.name)} ${base.style ?? 'dress'} carries the outfit on its own',
        );
  var colourScore = main.score;
  var colourText = main.text;
  if (shoes != null) {
    final s1 = relate(shoes.colour, base.colour), s2 = bottom != null ? relate(shoes.colour, bottom.colour) : s1;
    final worst = math.min(s1.score, s2.score);
    colourScore = 0.8 * colourScore + 0.2 * worst;
    if (shoes.colour.name == base.colour.name || (shoes.colour.neutral && shoes.colour.lab[0] > 85 && base.colour.lab[0] > 85)) {
      colourText += '; ${_lower(shoes.colour.name)} shoes echo the top';
    } else if (worst < 0.4) {
      colourText += '; the ${_lower(shoes.colour.name)} shoes fight it a little';
    }
  }
  if (outer != null) colourScore = 0.85 * colourScore + 0.15 * relate(outer.colour, base.colour).score;
  final extra = _find(pieces, (p) => p.category == Category.accessory);
  if (extra != null) {
    final echo = pieces.where((p) => p != extra && p.category != Category.shoes && p.colour.name == extra.colour.name).firstOrNull;
    colourText += echo != null ? '; the ${_lower(extra.name)} picks up the ${_lower(extra.colour.name)}' : '; the ${_lower(extra.name)} finishes it';
  }
  final prints = pieces.where((p) => p.patterned && p.category != Category.shoes).toList();
  if (prints.length >= 2) {
    colourScore -= patternClash;
    colourText += '; two patterns compete — let one lead';
  } else if (prints.length == 1 && pieces.where((p) => p != prints.first && p.category != Category.shoes).every((p) => p.colour.neutral)) {
    colourText += '; plain pieces let the ${prints.first.name.toLowerCase()} stand out';
  }
  if (mixedDenim(pieces) != null) {
    colourScore -= denimClash;
    colourText += '; two denim washes — one wash looks more deliberate';
  }
  final vote = ctx.votes[main.relation.name] ?? 0;
  colourScore = (colourScore + 0.04 * vote.clamp(-3, 3)).clamp(0.0, 1.0);
  reasons.add(Reason('colour', 'Colour', colourText));
  // ---- weather and layers
  final need = neededWarmth(ctx.temp);
  final have = math.max(base.warmth, bottom != null ? 1 : 0) + (outer?.warmth ?? 0);
  final weatherScore = math.max(
    0.0,
    1 - 0.35 * (have - need).abs() - 0.2 * math.min(2, offSeason(pieces, ctx).length) - (coldLegs(bottom, ctx) ? 0.25 : 0) - (rainShy(shoes, ctx) ? 0.2 : 0),
  );
  final t = ctx.temp.round();
  String wtext;
  if (outer != null) {
    wtext = '$t°: the ${_lower(outer.name)} ${isPluralName(outer.name) ? 'go' : 'goes'} over this';
  } else if (have > need) {
    wtext = '$t°: the ${_lower(base.name)} may feel warm today';
  } else if (need == 1) {
    wtext = '$t° today: one breathable layer is enough';
  } else if (have >= need) {
    wtext = '$t°: the ${_lower(base.name)} ${_is(base.name)} warm enough on ${isPluralName(base.name) ? 'their' : 'its'} own';
  } else {
    wtext = '$t°: you may want a layer over this';
  }
  if (ctx.rain > 0.5 && bottom != null && bottom.colour.lab[0] < 45) {
    wtext += '; dark bottoms hide rain splashes';
  } else if (ctx.rain > 0.5) {
    wtext += '; rain likely — take an umbrella';
  }
  if (rainShy(shoes, ctx)) wtext += '; the ${_lower(shoes!.name)} won’t like the rain';
  if (coldLegs(bottom, ctx)) wtext += '; bare legs may feel cold — trousers would be warmer';
  final off = offSeason(pieces, ctx);
  if (off.isNotEmpty) wtext += '; the ${_lower(off.first.name)} ${_is(off.first.name)} more of a ${_lower(off.first.seasons.first)} piece';
  reasons.add(Reason('weather', 'Layers & weather', wtext));
  // ---- occasion
  final fit = pieces
      .where((p) => p.category != Category.shoes)
      .map((p) => p.occasions.isEmpty ? 0.6 : (p.occasions.contains(ctx.occasion) ? 1.0 : 0.2))
      .toList();
  final occScore = fit.isEmpty ? 0.6 : fit.reduce((a, b) => a + b) / fit.length;
  final offPiece = _find(pieces, (p) => p.occasions.isNotEmpty && !p.occasions.contains(ctx.occasion) && p.category != Category.shoes);
  reasons.add(
    Reason(
      'occasion',
      'Occasion',
      occScore > 0.8
          ? 'Every piece works for ${_lower(ctx.occasion)}'
          : offPiece != null
          ? 'The ${_lower(offPiece.name)} ${_is(offPiece.name)} less suited to ${_lower(ctx.occasion)}'
          : 'Fine for ${_lower(ctx.occasion)}',
    ),
  );
  // ---- rotation
  final owned = pieces.where((p) => p.owned && p.lastWorn != null).toList();
  var rotScore = 0.7;
  var rtext = 'Mixes pieces you wear often with ones you don’t';
  if (owned.isNotEmpty) {
    final fresh = owned.reduce((a, b) => (a.lastWorn ?? 0) >= (b.lastWorn ?? 0) ? a : b);
    final recent = owned.where((p) => !p.neverWorn && (p.lastWorn ?? 99) <= 1).toList();
    rotScore = math.min(1.0, owned.fold<double>(0, (a, p) => a + math.min(1.0, (p.lastWorn ?? 30) / 7)) / owned.length);
    final firstWear = owned.where((p) => p.neverWorn).firstOrNull;
    if (recent.isNotEmpty) {
      rtext = 'You wore the ${_lower(recent.first.name)} ${recent.first.lastWorn == 0 ? 'today' : 'yesterday'}';
    } else if (firstWear != null) {
      rtext = 'Gives the ${_lower(firstWear.name)} ${isPluralName(firstWear.name) ? 'their' : 'its'} first outing';
    } else if ((fresh.lastWorn ?? 0) >= 10) {
      rtext =
          'The ${_lower(fresh.name)} ${isPluralName(fresh.name) ? 'haven\'t' : 'hasn\'t'} been worn for ${fresh.lastWorn! >= 60 ? 'a couple of months' : '${fresh.lastWorn} days'}';
    } else {
      rtext = 'Keeps your wear spread evenly';
    }
  }
  reasons.add(Reason('rotation', 'Rotation', rtext));
  final score = 0.45 * colourScore + 0.25 * weatherScore + 0.15 * occScore + 0.15 * rotScore;
  return ScoredOutfit(pieces, score, main.relation, main.contrast, reasons, Layers(base, outer, outer == null && need == 1 ? 'too warm today' : null), {
    'colour': colourScore,
    'weather': weatherScore,
    'occasion': occScore,
    'rotation': rotScore,
  });
}

/// All sensible outfits from the pieces given, best first.
List<ScoredOutfit> generate(List<Piece> pieces, OutfitContext ctx, [int limit = 40]) {
  List<Piece> by(Category c) => pieces.where((p) => p.category == c).toList();
  final tops = by(Category.top), bottoms = by(Category.bottom), dresses = by(Category.dress), outers = by(Category.outer), shoes = by(Category.shoes);
  final extras = by(Category.accessory);
  final need = neededWarmth(ctx.temp);
  // every pair is ranked by a quick colour check first, so big closets still get their best
  // pairs considered (not just the first tops in the list)
  final pairs = <(List<Piece>, double)>[];
  for (final t in tops) {
    for (final b in bottoms) {
      pairs.add(([t, b], relateScore(t.colour, b.colour) + 0.1 * ((t.lastWorn ?? 30) + (b.lastWorn ?? 30)).clamp(0, 20) / 20));
    }
  }
  pairs.sort((a, b) => b.$2.compareTo(a.$2));
  final bases = <List<Piece>>[
    for (final p in pairs.take(600)) p.$1,
    for (final d in dresses) [d],
  ];
  final out = <(List<Piece>, double)>[];
  for (final combo in bases) {
    var set = List<Piece>.from(combo);
    if (shoes.isNotEmpty) {
      // only the few shoes whose colours suit the pair get a full score
      final cands = shoes.length <= 3
          ? shoes
          : ([...shoes]..sort((x, y) {
                  double q(Piece p) => math.min(relateScore(p.colour, combo.first.colour), combo.length > 1 ? relateScore(p.colour, combo[1].colour) : 1);
                  return q(y).compareTo(q(x));
                }))
                .take(3);
      var best = shoes.first;
      var bs = -1.0;
      for (final s in cands) {
        final v = quickScore([...combo, s], ctx);
        if (v > bs) {
          bs = v;
          best = s;
        }
      }
      set.add(best);
    }
    if (need > 1 && outers.isNotEmpty) {
      Piece? best;
      var bs = quickScore(set, ctx);
      for (final o in outers) {
        final v = quickScore([...set, o], ctx);
        if (v > bs) {
          bs = v;
          best = o;
        }
      }
      if (best != null) set = [...set, best];
    }
    // an accessory joins only when its colour suits the base piece and the bottom
    if (extras.isNotEmpty) {
      Piece? best;
      var bs = 0.85;
      for (final a in extras) {
        final v = math.min(relateScore(a.colour, combo.first.colour), combo.length > 1 ? relateScore(a.colour, combo[1].colour) : 1.0);
        if (v >= bs) {
          bs = v;
          best = a;
        }
      }
      if (best != null) set = [...set, best];
    }
    out.add((set, quickScore(set, ctx)));
  }
  out.sort((a, b) => b.$2.compareTo(a.$2));
  // diversity: at most two outfits per top or bottom come first; the rest follow, best first
  // (deferred, never dropped). Only the picks get their reasons.
  final first = <List<Piece>>[], later = <List<Piece>>[];
  final used = <String, int>{};
  for (final (set, _) in out) {
    final keys = set.where((p) => p.category != Category.shoes && p.category != Category.accessory && p.category != Category.outer).map((p) => p.key);
    if (keys.any((k) => (used[k] ?? 0) >= 2)) {
      later.add(set);
      continue;
    }
    for (final k in keys) {
      used[k] = (used[k] ?? 0) + 1;
    }
    first.add(set);
  }
  return [
    for (final set in [...first, ...later].take(limit)) scoreOutfit(set, ctx),
  ];
}

List<Category> _partners(Category c) => switch (c) {
  Category.top => [Category.bottom],
  Category.bottom => [Category.top],
  Category.outer => [Category.top, Category.dress],
  Category.shoes => [Category.top, Category.dress, Category.bottom],
  Category.dress => [Category.shoes, Category.outer],
  Category.accessory => [Category.top, Category.bottom, Category.dress],
};

/// How many outfits from the closet a product would complete (pairs at a good colour score).
int fitsCount(Product p, List<Piece> closet) => fitsWith(p, closet).length;

/// The owned piece that pairs well with the most other pieces (and how many), if any pair at all.
(Piece, int)? mostVersatile(List<Piece> closet) {
  final owned = closet.where((p) => p.owned && p.category != Category.accessory).toList();
  (Piece, int)? best;
  // tops and bottoms, paired with each other: shoes and layers go with nearly everything (and a
  // dress's only partners are those), so counting them would always crown the same kinds of piece
  for (final p in owned.where((p) => p.category == Category.top || p.category == Category.bottom)) {
    final cats = _partners(p.category);
    var n = 0;
    for (final q in owned) {
      if (!identical(p, q) && cats.contains(q.category) && relateScore(p.colour, q.colour) >= 0.75) n++;
    }
    if (n > 0 && (best == null || n > best.$2)) best = (p, n);
  }
  return best;
}

/// The closet pieces a product pairs well with, best matches first.
List<Piece> fitsWith(Product p, List<Piece> closet) {
  final pc = productPiece(p);
  final cats = _partners(p.category);
  final out = closet.where((q) => cats.contains(q.category) && relateScore(pc.colour, q.colour) >= 0.75).toList();
  out.sort((a, b) => relateScore(pc.colour, b.colour).compareTo(relateScore(pc.colour, a.colour)));
  return out;
}

class Look {
  final String id, title, occasion;
  final ScoredOutfit outfit;
  final List<Piece> owned, missing;
  final int total;
  Look(this.id, this.title, this.occasion, this.outfit, this.owned, this.missing, this.total);
}

/// Shop-a-look: complete outfits built on the user's own pieces, with the missing pieces from the catalog.
List<Look> buildLooks(List<Piece> closet, List<Product> products, OutfitContext ctx, List<String> occasions) {
  // never suggest buying what is already in the closet (same kind, same colour)
  bool owned(Piece c) => closet.any((o) => o.owned && o.category == c.category && o.colour.name == c.colour.name && (o.style == null || o.style == c.style));
  final catalog = products.map(productPiece).where((c) => !owned(c)).toList();
  final looks = <Look>[];
  final seen = <String>{};
  final seeds = closet.where((p) => p.category == Category.top || p.category == Category.bottom || p.category == Category.dress).take(12).toList();
  for (final occ in occasions) {
    final c = ctx.copyWith(occasion: occ);
    final pool = [...closet, ...catalog.where((p) => p.occasions.contains(occ))];
    for (final seed in seeds) {
      final options = generate(
        pool.where((p) => p.category != seed.category || p.key == seed.key).toList(),
        c,
        30,
      ).where((o) => o.pieces.any((p) => p.key == seed.key) && o.pieces.any((p) => !p.owned)).toList();
      if (options.isEmpty) continue;
      final best = options.first;
      final key = (best.pieces.map((p) => p.key).toList()..sort()).join('|');
      if (!seen.add(key)) continue;
      final owned = best.pieces.where((p) => p.owned).toList(), missing = best.pieces.where((p) => !p.owned).toList();
      final total = missing.fold<int>(0, (a, p) => a + (p.product?.offers.first.price ?? 0));
      looks.add(Look(key, lookTitle(occ, best), occ, best, owned, missing, total));
    }
  }
  // a closet with little to build on (new, or only shoes and bags): complete looks from the shop
  // too, so there are always combinations to see (a top or dress at a time, in turn)
  if (looks.length < 4) {
    final tops = catalog.where((p) => p.category == Category.top || p.category == Category.dress).toList();
    final bottoms = catalog.where((p) => p.category == Category.bottom).toList();
    final shopSeeds = <Piece>[for (var i = 0; i < math.max(tops.length, bottoms.length); i++) ...[if (i < tops.length) tops[i], if (i < bottoms.length) bottoms[i]]];
    for (final occ in occasions) {
      final c = ctx.copyWith(occasion: occ);
      final pool = [...closet, ...catalog.where((p) => p.occasions.contains(occ))];
      for (final seed in shopSeeds.where((p) => p.occasions.contains(occ)).take(10)) {
        if (looks.length >= 8) break;
        final options = generate(pool.where((p) => p.category != seed.category || p.key == seed.key).toList(), c, 20).where((o) => o.pieces.any((p) => p.key == seed.key)).toList();
        if (options.isEmpty) continue;
        final best = options.first;
        final key = (best.pieces.map((p) => p.key).toList()..sort()).join('|');
        if (!seen.add(key)) continue;
        final owned = best.pieces.where((p) => p.owned).toList(), missing = best.pieces.where((p) => !p.owned).toList();
        final total = missing.fold<int>(0, (a, p) => a + (p.product?.offers.first.price ?? 0));
        looks.add(Look(key, lookTitle(occ, best), occ, best, owned, missing, total));
      }
    }
  }
  looks.sort((a, b) => a.missing.length != b.missing.length ? a.missing.length - b.missing.length : b.outfit.score.compareTo(a.outfit.score));
  return looks.take(12).toList();
}

String lookTitle(String occ, ScoredOutfit o) {
  const names = {
    'Office': ['Smart casual', 'Desk to dinner', 'Client day'],
    'College': ['Campus easy', 'Lecture day'],
    'Casual': ['Easy everyday', 'Off-duty'],
    'Weekend': ['Weekend', 'Sunday market', 'Brunch'],
    'Evenings out': ['Dinner date', 'Night out'],
    'Gym': ['Gym'],
    'Travel': ['Airport easy', 'Travel day'],
  };
  final list = names[occ] ?? [occ];
  final colours = o.pieces
      .where((p) => p.category != Category.shoes && p.category != Category.accessory)
      .map((p) => _lower(p.colour.name))
      .toSet()
      .take(2)
      .toList();
  return '${list[(o.pieces.first.key.length + colours.length) % list.length]} in ${colours.join(' & ')}';
}

ColourInfo colourInfoOf(Colour c, [double share = 1]) => ColourInfo(hex: c.hex, name: c.name, share: share, lab: c.lab, neutral: c.neutral);

class TripPlan {
  final List<ScoredOutfit> days;
  final List<Piece> pack;
  TripPlan(this.days, this.pack);
}

/// Outfits for [nights] days that share as many pieces as possible: each day takes the outfit
/// that adds the fewest new pieces to the bag (ties go to the better-scored outfit), never the
/// same outfit twice in a row.
TripPlan planTrip(List<Piece> pieces, OutfitContext ctx, int days) {
  final options = generate(pieces, ctx, 80);
  final pack = <String, Piece>{};
  final chosen = <ScoredOutfit>[];
  final usedCount = <String, int>{};
  for (var d = 0; d < days && options.isNotEmpty; d++) {
    ScoredOutfit? best;
    var bestCost = double.infinity;
    for (final o in options) {
      final key = o.pieces.map((p) => p.key).join('|');
      if (chosen.isNotEmpty && chosen.last.pieces.map((p) => p.key).join('|') == key) continue;
      final repeats = usedCount[key] ?? 0;
      final added = o.pieces.where((p) => !pack.containsKey(p.key)).length;
      final cost = added + 1.2 * repeats - o.score;
      if (cost < bestCost) {
        bestCost = cost;
        best = o;
      }
    }
    best ??= options.first;
    chosen.add(best);
    final key = best.pieces.map((p) => p.key).join('|');
    usedCount[key] = (usedCount[key] ?? 0) + 1;
    for (final p in best.pieces) {
      pack[p.key] = p;
    }
  }
  final list = pack.values.toList()..sort((a, b) => a.category.index - b.category.index);
  return TripPlan(chosen, list);
}

/// A week of outfits: one per day with that day's context, no outfit twice, and no piece
/// two days running. Days with no possible outfit are left out.
List<ScoredOutfit?> planWeek(List<Piece> pieces, List<OutfitContext> days, {Map<int, List<String>> fixed = const {}}) {
  final out = <ScoredOutfit?>[];
  final usedOutfits = <String>{for (final f in fixed.values) (List.of(f)..sort()).join('|')};
  Set<String> yesterday = {};
  for (var d = 0; d < days.length; d++) {
    final ctx = days[d];
    // days already planned or worn stay as they are, but count as "yesterday" for the next one
    final kept = fixed[d];
    if (kept != null) {
      out.add(null);
      yesterday = kept.toSet();
      continue;
    }
    final options = generate(pieces, ctx, 40);
    ScoredOutfit? pick;
    for (final o in options) {
      final keys = o.pieces.map((p) => p.key).toList();
      final key = (List.of(keys)..sort()).join('|');
      if (usedOutfits.contains(key)) continue;
      final tomorrow = fixed[d + 1]?.toSet() ?? const <String>{};
      if (keys.any((k) => tomorrow.contains(k) && o.pieces.firstWhere((p) => p.key == k).category != Category.shoes)) continue;
      if (keys.any((k) => yesterday.contains(k) && o.pieces.firstWhere((p) => p.key == k).category != Category.shoes)) continue;
      pick = o;
      break;
    }
    pick ??= options.isEmpty ? null : options.first;
    out.add(pick);
    if (pick != null) {
      usedOutfits.add((pick.pieces.map((p) => p.key).toList()..sort()).join('|'));
      yesterday = pick.pieces.map((p) => p.key).toSet();
    } else {
      yesterday = {};
    }
  }
  return out;
}

/// The best outfits that include [piece], whatever it is (a jacket on a hot day, the second-best
/// shoes): outfits are built from the rest of the closet and the piece is put into its slot.
List<ScoredOutfit> outfitsWith(Piece piece, List<Piece> pieces, OutfitContext ctx, [int limit = 20]) {
  final others = pieces.where((p) => p.key != piece.key).toList();
  if (piece.category == Category.top || piece.category == Category.bottom || piece.category == Category.dress) {
    final pool = [...others.where((p) => p.category != piece.category), piece];
    return generate(pool, ctx, limit * 2).where((o) => o.pieces.any((p) => p.key == piece.key)).take(limit).toList();
  }
  final seen = <String>{};
  final out = <ScoredOutfit>[];
  for (final o in generate(others.where((p) => p.category != piece.category).toList(), ctx, limit * 2)) {
    final set = [...o.pieces, piece];
    if (seen.add((set.map((p) => p.key).toList()..sort()).join('|'))) out.add(scoreOutfit(set, ctx));
  }
  out.sort((a, b) => b.score.compareTo(a.score));
  return out.take(limit).toList();
}
