import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/outfits.dart';
import '../logic/shop.dart';
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'import.dart' show LooksStrip;
import '../tryon/compose.dart' show isClothesKind;
import '../tryon/scene.dart' show FitAdjust, TryPiece, tryOnLayer;
import '../tryon/thumbs.dart';

part 'outfits/why.dart';
part 'outfits/planner.dart';
part 'outfits/saved.dart';
part 'outfits/builder.dart';

String _lower(String s) => s.toLowerCase();

/// Log an outfit as worn today. Undo takes back only what this added, so a piece logged
/// earlier on its own stays in the log.
void logOutfit(BuildContext context, AppStore s, List<Piece> pieces) {
  final already = s.wearOn(todayISO())?.itemIds.toSet() ?? <String>{};
  final added = pieces.where((p) => p.owned && !already.contains(p.key)).map((p) => p.key).toList();
  s.logWear(added);
  context.toast('Logged as today’s outfit', undo: () => s.unlogWear(added));
}

/// Today's outfits on another thread (for big closets).
Future<List<ScoredOutfit>> _generateInBackground(List<Piece> pieces, OutfitContext ctx) =>
    kIsWeb ? Future(() => generate(pieces, ctx)) : Isolate.run(() => generate(pieces, ctx));

/// planWeek on another thread (a top-level function, so the closure carries only these values).
Future<List<ScoredOutfit?>> _planWeekInBackground(List<Piece> pieces, List<OutfitContext> days, Map<int, List<String>> fixed) =>
    kIsWeb ? Future(() => planWeek(pieces, days, fixed: fixed)) : Isolate.run(() => planWeek(pieces, days, fixed: fixed));

/// The pieces that make an outfit what it is (top or dress, and bottoms): shoes and extras vary.
String coreOutfitKey(Iterable<Piece> pieces) =>
    AppStore.outfitKey(pieces.where((p) => p.category == Category.top || p.category == Category.dress || p.category == Category.bottom).map((p) => p.key));

/// Hidden as this exact set, or by its core ("Not again" on yesterday's outfit).
bool isHiddenOutfit(Set<String> hidden, Iterable<Piece> pieces) =>
    hidden.contains(AppStore.outfitKey(pieces.map((p) => p.key))) || hidden.contains(coreOutfitKey(pieces));

String _idsOf(ScoredOutfit o) => o.pieces.map((p) => p.key).join(',');
const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _wdLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

class OutfitsTab extends StatelessWidget {
  const OutfitsTab({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: outfitsView,
      builder: (context, view, _) {
        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Outfits', style: T.h1),
            const SizedBox(height: 14),
            Seg(options: const ['Today', 'Planner', 'Saved'], index: view, onChanged: (i) => outfitsView.value = i),
          ],
        );
        return switch (view) {
          1 => PlannerView(header: header),
          2 => SavedView(header: header),
          _ => TodayView(header: header),
        };
      },
    );
  }
}

class TodayView extends StatefulWidget {
  final Widget header;
  const TodayView({super.key, required this.header});
  @override
  State<TodayView> createState() => _TodayViewState();
}

class _TodayViewState extends State<TodayView> {
  int i = 0;
  String? lastOcc;
  final pager = PageController(viewportFraction: 1);

  @override
  void dispose() {
    pager.dispose();
    super.dispose();
  }

  List<ScoredOutfit> outfits = [];
  String cacheKey = '';
  String? shownKey;
  List<String> _shownKeys = const []; // the shown outfit's pieces in their original order
  List<ScoredOutfit> _list = const []; // what the pager shows now (callbacks must not use an old list)
  String _day = todayISO();
  bool _generating = false;
  String _outfitsFor = ''; // the occasion and day [outfits] were worked out for

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final ctx = s.outfitContext;
    if (_day != todayISO()) {
      // a new day: start from the top of today's picks
      _day = todayISO();
      shownKey = null;
      i = 0;
      if (pager.hasClients) pager.jumpToPage(0);
      // (jumping reports the old first page as shown: forget it again)
      shownKey = null;
      _shownKeys = const [];
    }
    final key = '${s.version}|${ctx.temp}|${ctx.rain}|${ctx.occasion}|$_day';
    if (key != cacheKey) {
      cacheKey = key;
      final hidden = s.hiddenOutfits, avail = s.available;
      List<ScoredOutfit> visible(List<ScoredOutfit> all) => all.where((o) => !isHiddenOutfit(hidden, o.pieces)).toList();
      final forCtx = '${ctx.occasion}|$_day';
      if (avail.length <= 80) {
        outfits = visible(generate(avail, ctx));
        _outfitsFor = forCtx;
        _generating = false;
      } else {
        // a big closet: work it out on another thread. Meanwhile keep the last picks only if they
        // were for the same occasion and day, minus anything hidden or no longer available.
        _generating = true;
        if (_outfitsFor != forCtx) {
          outfits = const [];
        } else {
          final ok = {for (final p in avail) p.key};
          outfits = visible(outfits).where((o) => o.pieces.every((p) => !p.owned || ok.contains(p.key))).toList();
        }
        _generateInBackground(avail, ctx).then((all) {
          if (!mounted || cacheKey != key) return;
          setState(() {
            outfits = visible(all);
            _outfitsFor = forCtx;
            _generating = false;
          });
        });
      }
    }
    if (lastOcc != ctx.occasion) {
      lastOcc = ctx.occasion;
      i = 0;
      if (pager.hasClients) pager.jumpToPage(0);
      shownKey = null;
      _shownKeys = const [];
    }
    // a plan for today comes first
    final plan = s.plans[todayISO()];
    final planned = plan == null ? <Piece>[] : s.resolve(plan.itemIds);
    final hasPlan = planned.any((p) => p.category == Category.top || p.category == Category.dress);
    final list = [if (hasPlan) scoreOutfit(planned, ctx.copyWith(occasion: plan!.occasion)), ...outfits];
    // keep showing the same outfit when the list is rebuilt (after "Wear this", a weather update…),
    // even when the new ranking would no longer put those exact pieces together
    if (shownKey != null && list.isNotEmpty) {
      var at = list.indexWhere((x) => AppStore.outfitKey(x.pieces.map((p) => p.key)) == shownKey);
      if (at < 0) {
        // only while every piece is still there, out of the wash, and the outfit was not hidden
        final avail = {for (final p in s.available) p.key};
        final ps = s.resolve(_shownKeys);
        final ok =
            ps.length == _shownKeys.length &&
            _shownKeys.every((k) => k.startsWith('p:') || avail.contains(k)) &&
            !s.hiddenOutfits.contains(shownKey) &&
            ps.any((p) => p.category == Category.top || p.category == Category.dress);
        if (ok) {
          at = math.min(i % (list.length + 1), list.length);
          list.insert(at, scoreOutfit(ps, ctx));
        } else {
          shownKey = null;
          _shownKeys = const [];
        }
      }
      if (at >= 0 && at != i % list.length) {
        i = at;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (pager.hasClients && pager.page?.round() != at) pager.jumpToPage(at);
        });
      }
    }
    _list = list;
    final o = list.isEmpty ? null : list[i % list.length];
    shownKey = o == null ? null : AppStore.outfitKey(o.pieces.map((p) => p.key));
    _shownKeys = o == null ? const [] : o.pieces.map((p) => p.key).toList();
    final isPlanned = hasPlan && i % list.length == 0;
    final todayLog = s.wearOn(todayISO());
    final saved = o == null ? null : s.savedOutfit(o.pieces.where((p) => p.owned).map((p) => p.key));
    final wornNow = o != null && todayLog != null && o.pieces.where((p) => p.owned).every((p) => todayLog.itemIds.contains(p.key));
    final occList = {...s.occasions, ctx.occasion}.toList();
    // a shop suggestion: something not owned that goes with at least three pieces
    (Product, int)? suggestion;
    if (s.catalog != null && s.setting<bool>('shopSuggestions', true) && s.pieces.length >= 3) {
      final owned = s.pieces.map((p) => '${p.category.name}:${_lower(p.colour.name)}').toSet();
      for (final p in s.shopProducts) {
        if (owned.contains('${p.category.name}:${_lower(p.colourName)}')) continue;
        final n = fitsCount(p, s.pieces);
        if (n >= 3 && (suggestion == null || n > suggestion.$2)) suggestion = (p, n);
      }
    }
    return Screen(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
      onRefresh: () => s.refreshWeather(force: true),
      children: [
        widget.header,
        if (o == null && _generating)
          Semantics(label: 'Finding outfits', child: const Shimmer(height: 420, radius: 26))
        else if (o == null)
          _MissingPieces(s: s)
        else ...[
          FCard(
            radius: 26,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (isPlanned) const Pill('Planned', tone: Tone.accent),
                          Pressable(
                            onTap: s.weather?.live == true ? null : () => context.go('/settings'),
                            child: Pill(
                              '${_wd[DateTime.now().weekday - 1]} · ${ctx.temp.round()}°${s.weather?.live == true ? (s.weather!.place.isNotEmpty ? ' · ${s.weather!.place}' : '') : ' (set in Settings)'}',
                              icon: (s.weather?.rain ?? 0) > 0.5 ? Icons.umbrella_outlined : null,
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Occasion',
                            color: T.card,
                            onSelected: (v) {
                              s.setSetting('todayOccasionDate', todayISO());
                              s.setSetting('todayOccasion', v);
                            },
                            itemBuilder: (_) => [for (final x in occList) PopupMenuItem(value: x, child: Text(x))],
                            child: Pill('${ctx.occasion}  ▾'),
                          ),
                        ],
                      ),
                    ),
                    Btn(
                      'Shuffle',
                      kind: BtnKind.ghost,
                      small: true,
                      icon: I.shuffle,
                      onTap: () {
                        if (pager.hasClients) {
                          pager.animateToPage((i + 1) % list.length, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 214 + MediaQuery.textScalerOf(context).scale(13) * 1.4 * 2 + 4,
                  child: PageView.builder(
                    controller: pager,
                    itemCount: list.length,
                    onPageChanged: (k) {
                      Haptics.tap();
                      setState(() {
                        i = k;
                        if (_list.isNotEmpty) {
                          shownKey = AppStore.outfitKey(_list[k % _list.length].pieces.map((p) => p.key));
                          _shownKeys = _list[k % _list.length].pieces.map((p) => p.key).toList();
                        }
                      });
                    },
                    itemBuilder: (context, k) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Collage(pieces: list[k].pieces),
                        const SizedBox(height: 14),
                        Text(
                          list[k].pieces.map((p) => p.name).join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: T.small.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var d = 0; d < list.length.clamp(0, 8); d++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: d == (i % list.length).clamp(0, 7) ? 18 : 6,
                        height: 6,
                        decoration: BoxDecoration(color: d == (i % list.length).clamp(0, 7) ? T.accent : T.line, borderRadius: BorderRadius.circular(3)),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: (c, a) => FadeTransition(
                          opacity: a,
                          child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: c),
                        ),
                        child: Btn(
                          key: ValueKey(wornNow),
                          wornNow ? 'Worn today' : 'Wear this',
                          icon: wornNow ? I.check : null,
                          kind: wornNow ? BtnKind.done : BtnKind.ink,
                          block: true,
                          // logged already: nothing to do here (pieces logged on their own stay logged)
                          onTap: wornNow ? null : () => logOutfit(context, s, o.pieces),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 64,
                      child: Semantics(
                        label: saved != null ? 'Remove from saved' : 'Save outfit',
                        child: Btn(
                          '',
                          kind: BtnKind.ghost,
                          icon: saved != null ? I.heartFull : I.heart,
                          onTap: () {
                            if (saved != null) {
                              s.deleteOutfit(saved.id);
                              context.toast('Removed from saved', undo: () => s.saveOutfit(saved));
                              return;
                            }
                            s.saveOutfit(
                              Outfit(
                                id: uid(),
                                name: '${ctx.occasion} · ${o.pieces.where((p) => p.category != Category.shoes).map((p) => _lower(p.colour.name)).join(' & ')}',
                                itemIds: o.pieces.where((p) => p.owned).map((p) => p.key).toList(),
                                createdAt: DateTime.now().millisecondsSinceEpoch,
                                collection: ctx.occasion,
                                source: 'auto',
                              ),
                            );
                            context.toast('Saved to your outfits');
                          },
                        ),
                      ),
                    ),
                    // see it on you (pieces with a real cutout)
                    if (o.pieces.any((p) => p.item?.image != null)) ...[
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 64,
                        child: Semantics(
                          label: 'Try it on',
                          child: Btn(
                            '',
                            kind: BtnKind.ghost,
                            icon: Icons.accessibility_new_rounded,
                            onTap: () => context.go('/tryon?ids=${o.pieces.where((p) => p.item?.image != null).map((p) => p.key).join(',')}'),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (wornNow && !s.plans.containsKey(addDays(todayISO(), 1)))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Btn(
                      'Plan tomorrow’s outfit',
                      kind: BtnKind.link,
                      small: true,
                      trailing: I.chevron,
                      onTap: () {
                        planDayRequest.value = addDays(todayISO(), 1);
                        outfitsView.value = 1;
                      },
                    ),
                  ),
              ],
            ),
          ),
          ?_YesterdayCheck.forStore(s),
          FCard(
            onTap: () => context.go('/why?ids=${_idsOf(o)}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Why this works', style: T.b15)),
                    Text(
                      'Details',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.accent),
                    ),
                  ],
                ),
                for (final r in o.reasons.take(3)) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(12)),
                        alignment: Alignment.center,
                        child: r.key == 'colour'
                            ? Swatches(o.pieces.where((p) => p.category != Category.shoes).take(2).map((p) => p.colour.hex).toList(), size: 13)
                            : Icon(r.key == 'weather' ? I.sun : I.briefcase, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.title, style: T.tinyMuted.copyWith(fontWeight: FontWeight.w600)),
                            Text(r.text, style: T.small),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (suggestion != null)
            FCard(
              color: T.accentSoft,
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              onTap: () => context.go('/product/${suggestion!.$1.id}'),
              child: Row(
                children: [
                  Tile(
                    width: 44,
                    height: 44,
                    radius: 12,
                    color: T.card,
                    child: ProductArt(product: suggestion.$1, size: 32),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${suggestion.$1.title} ${isPluralName(suggestion.$1.title) ? 'fit' : 'fits'} ${suggestion.$2} of your pieces',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: T.accentInk),
                        ),
                        Text('From ${money(bestOffer(suggestion.$1).price)} · compare stores', style: TextStyle(fontSize: 12, color: T.accentText)),
                      ],
                    ),
                  ),
                  Icon(I.chevron, color: T.accentText),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// Why there is no outfit yet, and the quickest way to get one.
class _MissingPieces extends StatelessWidget {
  final AppStore s;
  const _MissingPieces({required this.s});
  @override
  Widget build(BuildContext context) {
    final all = s.pieces, free = s.available;
    bool has(List<Piece> ps, Category c) => ps.any((p) => p.category == c);
    String title, text;
    var shop = false;
    if (all.isEmpty) {
      title = 'Your outfits start with your clothes';
      text = 'Add a few outfit photos — every piece is cut out and outfits appear here.';
    } else if (free.length < all.length && (has(all, Category.dress) || (has(all, Category.top) && has(all, Category.bottom)))) {
      title = 'Everything is in the wash';
      text = 'Mark pieces as back from the wash on their page and outfits come back.';
    } else if (has(all, Category.top) && !has(all, Category.bottom)) {
      title = 'Add a bottom to unlock outfits';
      text = 'You have ${plural(all.where((p) => p.category == Category.top).length, 'top')}. One pair of trousers, jeans or a skirt makes them into outfits.';
      shop = true;
    } else if (has(all, Category.bottom) && !has(all, Category.top)) {
      title = 'Add a top to unlock outfits';
      text = 'You have ${plural(all.where((p) => p.category == Category.bottom).length, 'bottom')}. One top makes them into outfits.';
      shop = true;
    } else {
      title = 'Not enough clothes yet';
      text = 'Add at least one top and one bottom, or a dress, and outfits appear here.';
    }
    return EmptyState(
      icon: I.layers,
      title: title,
      text: text,
      action: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.center,
        children: [
          Btn('Add clothes', onTap: () => context.go('/import')),
          if (shop) Btn('See what goes with them', kind: BtnKind.ghost, onTap: () => openTab(context, 2)),
        ],
      ),
    );
  }
}

/// "How was yesterday's outfit?" — one tap teaches the picks (and "Not again" hides that outfit).
class _YesterdayCheck extends StatelessWidget {
  final AppStore s;
  final String day;
  final List<Piece> pieces;
  const _YesterdayCheck(this.s, this.day, this.pieces);

  /// Shown the day after an outfit (a top or dress) was logged, until it is answered or dismissed.
  static Widget? forStore(AppStore s) {
    final day = addDays(todayISO(), -1);
    final log = s.wearOn(day);
    if (log == null || s.setting<List<String>>('askedDays', []).contains(day)) return null;
    final pieces = s.resolve(log.itemIds);
    if (!pieces.any((p) => p.category == Category.top || p.category == Category.dress)) return null;
    // not about the sample closet's made-up history
    if (pieces.every((p) => p.item?.notes.contains('sample item') ?? false)) return null;
    return _YesterdayCheck(s, day, pieces);
  }

  void _answer(BuildContext context, int vote) {
    final asked = s.setting<List<String>>('askedDays', []);
    s.setSetting('askedDays', [...asked.where((d) => daysBetween(d, todayISO()) < 30), day]);
    if (vote == 0) return;
    final rel = scoreOutfit(pieces, s.outfitContext).relation;
    final votes = s.setting<Map<String, int>>('votes', {});
    s.setSetting('votes', {...votes, rel.name: ((votes[rel.name] ?? 0) + vote).clamp(-3, 3)});
    final core = coreOutfitKey(pieces);
    final hiddenBefore = s.hiddenOutfits.toList();
    if (vote < 0) s.setSetting('hiddenOutfits', {...hiddenBefore, core}.toList());
    context.toast(
      vote > 0 ? 'Noted — more outfits like that' : 'Noted — you won’t see that one again',
      undo: () {
        s.setSetting('askedDays', asked);
        s.setSetting('votes', votes);
        s.setSetting('hiddenOutfits', hiddenBefore);
      },
    );
  }

  @override
  Widget build(BuildContext context) => FCard(
    radius: 20,
    padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
    child: Row(
      children: [
        Tile(
          width: 52,
          height: 52,
          radius: 14,
          color: tileBg(pieces.first.item),
          child: PieceArt(piece: pieces.first, size: 40),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How was yesterday’s outfit?', style: T.b14),
              Text(pieces.map((p) => p.name).join(' · '), style: T.tinyMuted, maxLines: 1, overflow: TextOverflow.ellipsis),
              // plain text links: they wrap on narrow screens and big text instead of overflowing
              Wrap(
                spacing: 18,
                children: [
                  for (final (label, v, c) in [('Loved it', 1, T.accent), ('Not again', -1, T.muted)])
                    Pressable(
                      label: label,
                      onTap: () => _answer(context, v),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(label, style: T.b14.copyWith(color: c)),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        IconBtn(I.close, label: 'Not now', size: 36, glass: true, onTap: () => _answer(context, 0)),
      ],
    ),
  );
}
