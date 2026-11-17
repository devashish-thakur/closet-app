import 'dart:isolate';
import 'dart:math' as math;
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
      List<ScoredOutfit> visible(List<ScoredOutfit> all) => all.where((o) => !hidden.contains(AppStore.outfitKey(o.pieces.map((p) => p.key)))).toList();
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

class WhyScreen extends StatefulWidget {
  final List<String> ids;
  const WhyScreen({super.key, required this.ids});
  @override
  State<WhyScreen> createState() => _WhyScreenState();
}

class _WhyScreenState extends State<WhyScreen> {
  int? vote;
  final shareKey = GlobalKey();

  /// The outfit picture with its one-line reason, as a PNG to send to friends.
  Future<void> _share(ScoredOutfit o) async {
    try {
      final anchor = shareAnchor(context, shareKey);
      final boundary = shareKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 3);
      final png = (await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List();
      img.dispose();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: 'fitted-outfit.png')],
          text: '${o.pieces.map((p) => p.name).join(' · ')} — picked with Fitted',
          sharePositionOrigin: anchor,
        ),
      );
    } catch (_) {
      if (mounted) context.toast('Could not share this outfit');
    }
  }

  static const relationName = {
    Relation.neutral: 'neutral pairings',
    Relation.accent: 'one accent colour',
    Relation.tonal: 'tonal outfits',
    Relation.analogous: 'neighbouring colours',
    Relation.complementary: 'bold opposites',
    Relation.clash: 'clashing colours',
  };

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final ctx = s.outfitContext;
    final pieces = s.resolve(widget.ids);
    final saved = s.savedOutfit(pieces.map((p) => p.key));
    final owned = pieces.where((p) => p.owned).map((p) => p.key).toList();
    final worn = owned.isNotEmpty && (s.wearOn(todayISO())?.itemIds.toSet().containsAll(owned) ?? false);
    if (pieces.isEmpty || !pieces.any((p) => p.category == Category.top || p.category == Category.dress)) {
      return const Screen(
        children: [
          Row(children: [BackBtn()]),
          EmptyState(icon: I.layers, title: 'This outfit is gone', text: 'One of its pieces was deleted or is no longer in the shop.'),
        ],
      );
    }
    final o = scoreOutfit(pieces, ctx);
    void cast(int v) {
      final nv = vote == v ? null : v;
      final delta = (nv ?? 0) - (vote ?? 0);
      setState(() => vote = nv);
      final votes = s.setting<Map<String, int>>('votes', {});
      s.setSetting('votes', {...votes, o.relation.name: (votes[o.relation.name] ?? 0) + delta});
      final kind = (relationLabel[o.relation] ?? 'colour pairing').toLowerCase();
      if (nv == 1) context.toast('Noted — more “$kind” outfits from now on');
      if (nv == -1) context.toast('Noted — fewer “$kind” outfits from now on');
    }

    Widget layerRow(String label, Widget value, {bool dashed = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: dashed ? null : T.accentSoft,
        borderRadius: BorderRadius.circular(12),
        border: dashed ? Border.all(color: T.borderStrong) : null,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 50,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: dashed ? T.muted : T.accentText),
            ),
          ),
          Expanded(child: value),
        ],
      ),
    );

    return Screen(
      bottom: ActionBar(
        column: true,
        children: [
          Text(
            vote == 1
                ? 'Noted — more ${relationName[o.relation]}'
                : (vote == -1 ? 'Noted — fewer ${relationName[o.relation]}' : 'Does this reasoning fit your taste?'),
            style: T.small.copyWith(fontWeight: FontWeight.w600),
          ),
          Row(
            children: [
              Expanded(
                child: Btn('More like this', block: true, kind: vote == 1 ? BtnKind.ink : BtnKind.ghost, onTap: () => cast(1)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Btn('Not my style', block: true, kind: vote == -1 ? BtnKind.ink : BtnKind.ghost, onTap: () => cast(-1)),
              ),
            ],
          ),
        ],
      ),
      children: [
        Row(
          children: [
            const BackBtn(label: 'Back to outfit'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Why this outfit', style: T.h2),
                  Text(pieces.map((p) => p.name).join(' · '), style: T.smallMuted, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            IconBtn(Icons.ios_share_rounded, label: 'Share this outfit', onTap: () => _share(o)),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(T.radius),
          child: RepaintBoundary(
            key: shareKey,
            child: Container(
              padding: const EdgeInsets.all(12),
              color: T.card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Collage(pieces: pieces, height: 220, bg: tint(pieces.first.colour.hex, 0.88)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Swatches(pieces.where((p) => p.category != Category.shoes).take(3).map((p) => p.colour.hex).toList(), size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(o.reason('colour').split(';').first, style: T.small.copyWith(fontWeight: FontWeight.w600), maxLines: 2),
                      ),
                      const SizedBox(width: 8),
                      Text('Fitted', style: T.d(13, color: T.accent)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Btn(
                worn ? 'Worn today' : 'Wear today',
                icon: worn ? I.check : null,
                kind: worn ? BtnKind.done : BtnKind.ink,
                small: true,
                block: true,
                onTap: worn ? null : () => logOutfit(context, s, pieces),
              ),
            ),
            const SizedBox(width: 10),
            Btn(
              saved != null ? 'Saved' : 'Save',
              small: true,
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
                    id: pieces.map((p) => p.key).join('|'),
                    name: pieces.where((p) => p.category != Category.shoes).map((p) => p.colour.name.toLowerCase()).join(' & '),
                    itemIds: pieces.map((p) => p.key).toList(),
                    createdAt: DateTime.now().millisecondsSinceEpoch,
                    collection: ctx.occasion,
                    source: 'auto',
                  ),
                );
                context.toast('Saved to your outfits');
              },
            ),
          ],
        ),
        _ScoreCard(o: o, ctx: ctx),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Colour', style: T.b15)),
                  Pill(relationLabel[o.relation]!, tone: Tone.accent),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final p in pieces.take(3))
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: hexColor(p.colour.hex),
                              shape: BoxShape.circle,
                              border: Border.all(color: T.borderStrong, width: 1.5),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.colour.name,
                                  style: T.tiny.copyWith(fontWeight: FontWeight.w500),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(p.category.name, style: T.tinyMuted),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    'Subtle',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.muted),
                  ),
                  Spacer(),
                  Text(
                    'Contrast',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.muted),
                  ),
                  Spacer(),
                  Text(
                    'Bold',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.muted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, c) {
                  final x = c.maxWidth * o.contrast;
                  return SizedBox(
                    height: 16,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 4,
                          child: Container(
                            height: 8,
                            decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 4,
                          child: Container(
                            width: x,
                            height: 8,
                            decoration: BoxDecoration(color: T.accent, borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                        Positioned(
                          left: (x - 8).clamp(0, c.maxWidth - 16),
                          top: 0,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(color: T.accent, width: 2.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              Text('${o.reason('colour')}.', style: T.small.copyWith(color: T.ink2, height: 1.45)),
            ],
          ),
        ),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Layers & weather', style: T.b15)),
                  Pill('${ctx.temp.round()}°${ctx.rain > 0.5 ? ' · rain likely' : ''}', tone: Tone.warn),
                ],
              ),
              const SizedBox(height: 10),
              layerRow('Base', Text(o.layers.base.name, style: T.small.copyWith(fontWeight: FontWeight.w700))),
              const SizedBox(height: 8),
              o.layers.outer != null
                  ? layerRow('Outer', Text(o.layers.outer!.name, style: T.small.copyWith(fontWeight: FontWeight.w700)))
                  : layerRow('Outer', Text('Skipped — ${o.layers.skippedOuter ?? 'not needed'}', style: T.smallMuted), dashed: true),
              const SizedBox(height: 10),
              Text('${o.reason('weather')}.', style: T.small.copyWith(color: T.ink2, height: 1.45)),
            ],
          ),
        ),
        Text('Worked out on your phone from colour rules, the weather, the occasion and what you\'ve worn. No AI model, nothing uploaded.', style: T.tinyMuted),
        Center(
          child: Btn(
            'Don’t suggest this outfit again',
            kind: BtnKind.link,
            color: T.muted,
            onTap: () {
              final keys = pieces.map((p) => p.key).toList();
              s.hideOutfit(keys, true);
              context.toast('You won’t see this one again', undo: () => s.hideOutfit(keys, false));
              Navigator.of(context).maybePop();
            },
          ),
        ),
      ],
    );
  }
}

class _ScoreCard extends StatelessWidget {
  final ScoredOutfit o;
  final OutfitContext ctx;
  const _ScoreCard({required this.o, required this.ctx});
  @override
  Widget build(BuildContext context) {
    const parts = [('colour', 'Colour', 45), ('weather', 'Weather', 25), ('occasion', 'Occasion', 15), ('rotation', 'Rotation', 15)];
    final pct = (o.score * 100).round();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: T.inverse, borderRadius: BorderRadius.circular(T.radius)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 84,
                height: 84,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: o.score,
                        strokeWidth: 8,
                        backgroundColor: const Color(0xFF2E3038),
                        color: const Color(0xFF8B7BFF),
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                    // shrinks with very large text instead of spilling out of the ring
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('$pct', style: T.d(26, color: Colors.white)),
                            const Text('match', style: TextStyle(fontSize: 11, color: Color(0xFFC9C9D1))),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    for (final (k, label, w) in parts) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$label · $w%',
                              style: const TextStyle(fontSize: 12, color: Color(0xFFC9C9D1), fontWeight: FontWeight.w500),
                            ),
                          ),
                          Text(
                            '${((o.parts[k] ?? 0) * 100).round()}',
                            style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: o.parts[k] ?? 0,
                          minHeight: 5,
                          backgroundColor: const Color(0xFF2E3038),
                          color: const Color(0xFF8B7BFF),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('How it scored · ${ctx.occasion} · ${ctx.temp.round()}°', style: const TextStyle(fontSize: 12, color: Color(0xFFC9C9D1))),
          const SizedBox(height: 10),
          for (final (k, label) in [('occasion', 'Occasion'), ('rotation', 'Rotation')])
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label: ',
                      style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    TextSpan(
                      text: '${o.reason(k)}.',
                      style: const TextStyle(color: Color(0xFFDADAE0)),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }
}

class PlannerView extends StatefulWidget {
  final Widget header;
  const PlannerView({super.key, required this.header});
  @override
  State<PlannerView> createState() => _PlannerViewState();
}

class _PlannerViewState extends State<PlannerView> {
  String sel = todayISO();

  @override
  void initState() {
    super.initState();
    planDayRequest.addListener(_openRequested);
    _openRequested();
  }

  @override
  void dispose() {
    planDayRequest.removeListener(_openRequested);
    super.dispose();
  }

  /// Open the picker for a day another screen asked for — once navigation has settled and the
  /// planner's page is the one on top (a request made from Notifications waits for it to close).
  void _openRequested([int tries = 0]) {
    if (planDayRequest.value == null || !mounted) return;
    // (never look up the route from initState: wait a frame first)
    final onTop = tries > 0 && ModalRoute.of(context)?.isCurrent == true && shellTab.value == 1 && outfitsView.value == 1;
    if (!onTop) {
      if (tries < 20) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openRequested(tries + 1));
        WidgetsBinding.instance.scheduleFrame(); // a post-frame callback alone doesn't bring a frame
      }
      return;
    }
    final d = planDayRequest.value!;
    planDayRequest.value = null;
    final s = context.storeRead, ctx = s.outfitContext;
    setState(() => sel = d);
    final label = d == addDays(todayISO(), 1) ? 'Tomorrow' : _wdLong[parseISO(d).weekday - 1];
    _pick(context, s, d, label, s.weather?.dayOf(d)?.max ?? ctx.temp, ctx.occasion);
  }

  /// Fill the open days of the coming week; days already planned or worn are left alone.
  bool _planning = false;

  Future<void> _planWeek(BuildContext context, AppStore s) async {
    if (_planning) return;
    final today = todayISO();
    final base = s.outfitContext;
    final work = s.occasions.where((o) => o != 'Weekend').firstOrNull ?? base.occasion;
    final days = [for (var k = 0; k < 7; k++) addDays(today, k)];
    final fixed = <int, List<String>>{
      for (var k = 0; k < 7; k++)
        if (s.wearOn(days[k]) != null) k: s.wearOn(days[k])!.itemIds else if (s.plans.containsKey(days[k])) k: s.plans[days[k]]!.itemIds,
    };
    if (fixed.length == 7) {
      context.toast('This week is already planned');
      return;
    }
    final ctxs = [
      for (final d in days)
        base.copyWith(
          temp: s.weather?.dayOf(d)?.max ?? base.temp,
          rain: s.weather?.dayOf(d)?.rain ?? 0,
          occasion: parseISO(d).weekday >= 6 && s.occasions.contains('Weekend') ? 'Weekend' : work,
        ),
    ];
    // worked out off the main thread so the screen stays smooth on big closets
    setState(() => _planning = true);
    final avail = s.available;
    final List<ScoredOutfit?> week;
    try {
      week = await _planWeekInBackground(avail, ctxs, fixed);
    } finally {
      if (mounted) setState(() => _planning = false);
    }
    if (!context.mounted) return;
    final free = days;
    final added = <String>[];
    for (var i = 0; i < free.length; i++) {
      final o = week[i];
      // a day planned or worn while this was working out is left as it is
      if (o == null || s.plans.containsKey(free[i]) || s.wearOn(free[i]) != null) continue;
      s.setPlan(Plan(free[i], o.pieces.map((p) => p.key).toList(), ctxs[i].occasion));
      added.add(free[i]);
    }
    if (added.isEmpty) {
      context.toast('Add a few more clothes to plan the week');
      return;
    }
    context.toast(
      'Planned ${plural(added.length, 'day')}',
      undo: () {
        for (final d in added) {
          s.clearPlan(d);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final ctx = s.outfitContext;
    final today = todayISO();
    final days = List.generate(7, (k) => addDays(today, k));
    double temp(String d) => s.weather?.dayOf(d)?.max ?? ctx.temp;
    String label(String d) => d == today ? 'Today' : (d == addDays(today, 1) ? 'Tomorrow' : _wdLong[parseISO(d).weekday - 1]);
    final later = s.plans.keys.where((d) => d.compareTo(days.last) > 0).toList()..sort();
    String laterLabel(String d) {
      final x = parseISO(d);
      return '${_wd[x.weekday - 1]} ${x.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][x.month - 1]}';
    }

    return Screen(
      children: [
        widget.header,
        Row(
          children: [
            Expanded(
              child: Btn(
                _planning ? 'Planning…' : 'Plan my week',
                small: true,
                icon: Icons.auto_awesome_outlined,
                onTap: _planning ? null : () => _planWeek(context, s),
              ),
            ),
          ],
        ),
        FCard(
          radius: 18,
          color: T.accentSoft,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => context.go('/trip'),
          child: Row(
            children: [
              Icon(Icons.luggage_outlined, color: T.accentInk),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pack for a trip',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T.accentInk),
                    ),
                    Text('Fewest pieces, a new outfit every day', style: TextStyle(fontSize: 12, color: T.accentText)),
                  ],
                ),
              ),
              Icon(I.chevron, color: T.accentText),
            ],
          ),
        ),
        Row(
          children: [
            for (final (k, d) in days.indexed) ...[
              if (k > 0) const SizedBox(width: 4),
              Expanded(
                child: Pressable(
                  selected: d == sel,
                  onTap: () => setState(() => sel = d),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 82),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: d == sel ? T.primary : T.card, borderRadius: BorderRadius.circular(16)),
                    child: DefaultTextStyle(
                      style: TextStyle(color: d == sel ? T.onPrimary : T.ink, fontFamily: T.body),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Opacity(
                            opacity: 0.75,
                            child: Text(_wd[parseISO(d).weekday - 1], style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                          Text('${int.parse(d.substring(8))}', style: T.d(17, color: d == sel ? T.onPrimary : T.ink)),
                          Opacity(
                            opacity: 0.75,
                            child: (s.weather?.dayOf(d)?.rain ?? 0) > 0.5
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.umbrella_outlined, size: 11, color: d == sel ? T.onPrimary : T.ink),
                                      Text('${temp(d).round()}°', style: const TextStyle(fontSize: 12)),
                                    ],
                                  )
                                : Text('${temp(d).round()}°', style: const TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (s.plans.containsKey(d) || s.wearOn(d) != null) ? (d == sel ? T.onPrimary : T.accent) : Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        for (final d in days) _dayRow(context, s, d, label(d), temp(d), ctx),
        // plans further ahead (a trip next month) are listed too
        if (later.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text('Later', style: T.h3),
          ),
          for (final d in later) _dayRow(context, s, d, laterLabel(d), temp(d), ctx),
        ],
      ],
    );
  }

  Widget _dayRow(BuildContext context, AppStore s, String d, String label, double t, OutfitContext ctx) {
    final plan = s.plans[d];
    final worn = s.wearOn(d);
    final ps = s.resolve(worn?.itemIds ?? plan?.itemIds ?? []);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      decoration: BoxDecoration(
        color: ps.isNotEmpty ? T.card : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: d == sel ? T.accent : (ps.isNotEmpty ? T.card : T.borderStrong), width: d == sel ? 2 : 1.5),
      ),
      child: Row(
        children: [
          Tile(
            width: 64,
            height: 64,
            radius: 14,
            color: ps.isNotEmpty ? tint(ps.first.colour.hex) : T.card,
            onTap: () {
              setState(() => sel = d);
              _pick(context, s, d, label, t, plan?.occasion ?? ctx.occasion);
            },
            child: ps.isNotEmpty
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final p in ps.where((p) => p.category != Category.shoes && p.category != Category.accessory).take(2)) PieceArt(piece: p, size: 30),
                    ],
                  )
                : Icon(I.plus, color: T.muted),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$label · ${t.round()}°', style: T.tinyMuted.copyWith(fontWeight: FontWeight.w600)),
                Text(plan?.occasion ?? (worn != null ? 'Worn' : 'Nothing planned'), style: T.b15),
                Text(
                  ps.isNotEmpty ? ps.map((p) => p.name).join(' · ') : 'Tap + to get a pick for that day',
                  style: T.tinyMuted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Pill(worn != null ? 'Worn' : (plan != null ? 'Planned' : 'Plan'), tone: worn != null ? Tone.ok : (plan != null ? Tone.accent : Tone.grey)),
        ],
      ),
    );
  }

  void _pick(BuildContext context, AppStore s, String d, String label, double t, String initialOcc) {
    var occ = initialOcc;
    showFSheet(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) {
          final ctx = s.outfitContext.copyWith(occasion: occ, temp: t, rain: s.weather?.dayOf(d)?.rain ?? 0);
          final options = generate(s.available, ctx, 6);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('$label · ${t.round()}°', style: T.h2),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final x in {...s.occasions, ...occasionsAll.take(4)}) FChip(x, on: occ == x, onTap: () => set(() => occ = x)),
                ],
              ),
              const SizedBox(height: 14),
              if (options.isEmpty) Text('Add more clothes to get picks.', style: T.smallMuted),
              for (final o in options.take(4)) ...[
                FCard(
                  border: Border.all(color: T.line),
                  onTap: () {
                    s.setPlan(Plan(d, o.pieces.map((p) => p.key).toList(), occ));
                    Navigator.pop(c);
                    context.toast('Planned for ${label.toLowerCase()}');
                  },
                  child: Row(
                    children: [
                      SizedBox(width: 110, child: Collage(pieces: o.pieces, height: 92)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(o.pieces.map((p) => p.name).join(' · '), style: T.small.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(o.reasons.first.text, style: T.tinyMuted),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (s.plans.containsKey(d) && d == todayISO()) ...[
                Btn(
                  'Wear today’s plan',
                  block: true,
                  onTap: () {
                    final ids = s.plans[d]!.itemIds.where((k) => !k.startsWith('p:')).toList();
                    Navigator.pop(c);
                    logOutfit(context, s, s.resolve(ids));
                  },
                ),
                const SizedBox(height: 10),
              ],
              if (s.plans.containsKey(d))
                Btn(
                  'Clear this day',
                  kind: BtnKind.ghost,
                  block: true,
                  onTap: () {
                    s.clearPlan(d);
                    Navigator.pop(c);
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

class SavedView extends StatefulWidget {
  final Widget header;
  const SavedView({super.key, required this.header});
  @override
  State<SavedView> createState() => _SavedViewState();
}

class _SavedViewState extends State<SavedView> {
  String col = 'All';
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final outfits = [...s.outfits]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final cols = ['All', ...outfits.map((o) => o.collection).whereType<String>().toSet()];
    if (!cols.contains(col)) col = 'All'; // its last outfit was removed
    final shown = col == 'All' ? outfits : outfits.where((o) => o.collection == col).toList();
    return Screen(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 100),
      fab: outfits.isEmpty
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: () => context.go('/builder'),
              backgroundColor: T.accent,
              foregroundColor: Colors.white,
              icon: const Icon(I.plus),
              label: const Text('New outfit', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
      children: [
        widget.header,
        if (outfits.isNotEmpty)
          HScroll(
            children: [for (final c in cols) FChip(c == 'All' ? 'All · ${outfits.length}' : c, on: col == c, onTap: () => setState(() => col = c))],
          ),
        if (outfits.isEmpty)
          EmptyState(
            icon: I.heart,
            title: 'No saved outfits yet',
            text: 'Tap the heart on an outfit you like, or build one yourself.',
            action: Btn('Build an outfit', onTap: () => context.go('/builder')),
          )
        else
          Grid2(
            children: [
              for (final o in shown)
                Builder(
                  builder: (context) {
                    final ps = s.resolve(o.itemIds);
                    final n = s.wears.where((w) => o.itemIds.every(w.itemIds.contains)).length;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            Pressable(
                              onTap: () => context.go('/why?ids=${o.itemIds.join(',')}'),
                              onLongPress: () => _manage(context, s, o),
                              child: Collage(pieces: ps, height: 176, bg: ps.isNotEmpty ? tint(ps.first.colour.hex) : T.fill),
                            ),
                            Positioned(
                              right: 8,
                              top: 8,
                              child: IconBtn(
                                I.heartFull,
                                label: 'Remove from saved',
                                glass: true,
                                size: 34,
                                fg: T.heart,
                                onTap: () {
                                  s.deleteOutfit(o.id);
                                  context.toast('Removed from saved', undo: () => s.saveOutfit(o));
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(o.name, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(n > 0 ? 'Worn ${plural(n, 'time')}' : 'Never worn', style: T.tinyMuted),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}

class BuilderScreen extends StatefulWidget {
  final String? withId;
  const BuilderScreen({super.key, this.withId});
  @override
  State<BuilderScreen> createState() => _BuilderScreenState();
}

class _BuilderScreenState extends State<BuilderScreen> {
  static const slots = [('top', 'Top'), ('bottom', 'Bottom'), ('shoes', 'Shoes'), ('outer', 'Layer'), ('accessory', 'Extra')];
  String slot = 'top';
  final pick = <String, String?>{};
  final name = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final w = context.storeRead.pieces.where((p) => p.key == widget.withId).firstOrNull;
    if (w != null) pick[w.category == Category.dress ? 'top' : w.category.name] = w.key;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final pieces = s.pieces;
    final chosen = pick.values.whereType<String>().map((k) => pieces.where((p) => p.key == k).firstOrNull).whereType<Piece>().toList();
    final anchor = chosen.where((p) => p.category == Category.top || p.category == Category.dress).firstOrNull;
    // with a top picked, everything else is ordered by how well it goes with it
    double fit(Piece p) => anchor == null ? 0 : relateScore(p.colour, anchor.colour);
    List<Piece> by(String sl) {
      final list = pieces.where((p) => sl == 'top' ? (p.category == Category.top || p.category == Category.dress) : p.category.name == sl).toList();
      if (anchor != null && sl != 'top') list.sort((a, b) => fit(b).compareTo(fit(a)));
      return list;
    }

    final bestKey = anchor != null && slot != 'top' && by(slot).isNotEmpty && fit(by(slot).first) >= 0.85 ? by(slot).first.key : null;
    final top = chosen.where((p) => p.category == Category.top || p.category == Category.dress).firstOrNull;
    final bottom = chosen.where((p) => p.category == Category.bottom).firstOrNull;
    final why = top != null && bottom != null
        ? relate(top.colour, bottom.colour).text
        : top?.category == Category.dress
        ? 'A dress works on its own — add shoes or a layer'
        : (top != null ? 'Now pick a bottom' : 'Pick a top or a dress to start');
    return Screen(
      bg: T.card,
      gap: 14,
      children: [
        Row(
          children: [
            const BackBtn(icon: I.close, label: 'Close builder'),
            const Expanded(
              child: Text(
                'New outfit',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            Btn(
              'Save',
              small: true,
              onTap: top == null
                  ? null
                  : () {
                      s.saveOutfit(
                        Outfit(
                          id: uid(),
                          name: name.text.trim().isNotEmpty ? name.text.trim() : chosen.map((p) => _lower(p.colour.name)).take(2).join(' & '),
                          itemIds: chosen.map((p) => p.key).toList(),
                          createdAt: DateTime.now().millisecondsSinceEpoch,
                          collection: s.outfitContext.occasion,
                          source: 'manual',
                        ),
                      );
                      context.toast('Outfit saved');
                      openTab(context, 1, view: 2);
                    },
            ),
          ],
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: chosen.isEmpty
              ? Container(
                  key: const ValueKey('empty'),
                  height: 260,
                  decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(20)),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(I.layers, size: 34, color: T.muted),
                      const SizedBox(height: 10),
                      Text('Your outfit comes together here', style: T.smallMuted),
                    ],
                  ),
                )
              : Collage(key: const ValueKey('outfit'), pieces: chosen, height: 260, bg: T.fill),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              if (top != null) ...[
                Swatches([top.colour.hex, if (bottom != null) bottom.colour.hex], size: 14),
                const SizedBox(width: 8),
              ],
              Expanded(child: Text(why, style: T.small)),
              if (top != null && (bottom != null || top.category == Category.dress))
                Btn('Why it works', kind: BtnKind.link, small: true, onTap: () => context.go('/why?ids=${chosen.map((p) => p.key).join(',')}')),
            ],
          ),
        ),
        TextField(
          controller: name,
          decoration: const InputDecoration(hintText: 'Name (optional)'),
        ),
        HScroll(
          gap: 6,
          children: [
            for (final (k, l) in slots)
              FChip(
                l,
                on: slot == k,
                leading: pick[k] != null ? Icon(I.check, size: 15, color: slot == k ? T.onPrimary : T.accent) : null,
                onTap: () => setState(() => slot = k),
              ),
          ],
        ),
        if (by(slot).isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('Nothing in this category yet.', style: T.smallMuted, textAlign: TextAlign.center),
          )
        else
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.82,
            padding: EdgeInsets.zero,
            children: [
              if (slot != 'top' && slot != 'bottom')
                Semantics(
                  button: true,
                  selected: pick[slot] == null,
                  label: 'No ${slots.firstWhere((x) => x.$1 == slot).$2.toLowerCase()}',
                  child: Tile(
                    radius: 18,
                    color: T.bg,
                    border: Border.all(color: pick[slot] == null ? T.accent : T.line, width: pick[slot] == null ? 2 : 1),
                    onTap: () => setState(() => pick[slot] = null),
                    child: Text('None', style: T.smallMuted.copyWith(fontWeight: FontWeight.w600)),
                  ),
                ),
              for (final p in by(slot))
                Semantics(
                  button: true,
                  selected: pick[slot] == p.key,
                  label: p.name,
                  child: Tile(
                    radius: 18,
                    color: tint(p.colour.hex),
                    border: Border.all(color: pick[slot] == p.key ? T.accent : Colors.transparent, width: 2),
                    onTap: () => setState(() {
                      final on = pick[slot] == p.key;
                      pick[slot] = on ? null : p.key;
                      if (slot == 'top' && p.category == Category.dress) pick['bottom'] = null;
                      if (!on) _advance(p);
                    }),
                    overlays: [
                      if (p.key == bestKey) const Positioned(left: 6, top: 6, child: Pill('Best match', tone: Tone.accent)),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 6,
                        child: Text(
                          p.name,
                          style: T.tiny.copyWith(fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: PieceArt(piece: p, size: 64),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  /// After a pick, move on to the next slot that still needs one (top → bottom → shoes).
  void _advance(Piece picked) {
    const order = ['top', 'bottom', 'shoes'];
    final at = order.indexOf(slot);
    if (at < 0) return;
    for (final next in order.skip(at + 1)) {
      if (next == 'bottom' && picked.category == Category.dress) continue;
      if (next == 'bottom' && pick['top'] != null && context.storeRead.pieces.any((p) => p.key == pick['top'] && p.category == Category.dress)) continue;
      if (pick[next] == null) {
        slot = next;
        return;
      }
    }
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

/// Long-press on a saved outfit: rename, move to a collection, wear, remove.
void _manage(BuildContext context, AppStore s, Outfit o) {
  final name = TextEditingController(text: o.name);
  final cols = {...s.outfits.map((x) => x.collection).whereType<String>(), ...s.occasions};
  var col = o.collection;
  showFSheet(
    context,
    (c) => StatefulBuilder(
      builder: (c, set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Collage(pieces: s.resolve(o.itemIds), height: 150),
          const SizedBox(height: 14),
          const FieldLabel('Name'),
          TextField(controller: name),
          const SizedBox(height: 14),
          const FieldLabel('Collection'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final x in cols) FChip(x, on: col == x, onTap: () => set(() => col = x))],
          ),
          const SizedBox(height: 18),
          Btn(
            'Save changes',
            block: true,
            onTap: () {
              o.name = name.text.trim().isEmpty ? o.name : name.text.trim();
              o.collection = col;
              s.saveOutfit(o);
              Navigator.pop(c);
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Btn(
                  'Wear today',
                  kind: BtnKind.ghost,
                  block: true,
                  onTap: () {
                    final ids = o.itemIds.where((k) => !k.startsWith('p:')).toList();
                    Navigator.pop(c);
                    logOutfit(context, s, s.resolve(ids));
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Btn(
                  'Remove',
                  kind: BtnKind.danger,
                  block: true,
                  onTap: () {
                    s.deleteOutfit(o.id);
                    Navigator.pop(c);
                    context.toast('Removed from saved', undo: () => s.saveOutfit(o));
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
