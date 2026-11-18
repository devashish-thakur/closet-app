import 'dart:math' as math;
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';

import '../engine/colors.dart';
import '../logic/outfits.dart';
import '../logic/shop.dart';
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../tryon/scene.dart' show straightIssuesOfCutout, tryOnLayer;
import '../tryon/straight.dart' show straightIssueFor;
import 'import.dart' show addPhotoToItem, cutoutNote;

part 'item/edit.dart';
part 'item/editor.dart';

class ItemDetail extends StatelessWidget {
  final String id;
  const ItemDetail({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final item = s.item(id);
    if (item == null) {
      return const Screen(
        children: [
          Row(children: [BackBtn()]),
          EmptyState(icon: I.hanger, text: 'This item was deleted.'),
        ],
      );
    }
    final worn = s.wearCounts[item.id] ?? 0;
    final l = s.lastWorn[item.id];
    final wornToday = s.wearOn(todayISO())?.itemIds.contains(item.id) ?? false;
    final me = s.pieces.where((p) => p.key == item.id).firstOrNull;
    final outfits = me == null ? const <ScoredOutfit>[] : outfitsWith(me, [...s.available, me], s.outfitContext, 12);
    final seen = <String>{};
    final pairs = <Item>[];
    for (final o in outfits) {
      for (final p in o.pieces) {
        if (p.key != item.id && p.item != null && seen.add(p.key)) pairs.add(p.item!);
      }
    }
    final withIt = outfits.take(3).toList();
    final history = [
      for (final w in s.wears)
        if (w.itemIds.contains(item.id)) w.date,
    ]..sort((a, b) => b.compareTo(a));
    final note = cutoutNote(item.notes);
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: T.card,
      bottomNavigationBar: ActionBar(
        children: [
          Expanded(
            child: Btn(
              wornToday ? 'Worn today' : 'Wear today',
              icon: wornToday ? I.check : null,
              kind: wornToday ? BtnKind.done : BtnKind.ink,
              block: true,
              onTap: () {
                if (wornToday) {
                  s.unlogWear([item.id]);
                  context.toast('Removed from today', undo: () => s.logWear([item.id]));
                } else {
                  s.logWear([item.id]);
                  context.toast('Logged as worn today');
                }
              },
            ),
          ),
          Btn('Plan', kind: BtnKind.ghost, onTap: () => _planWith(context, s, item)),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Stack(
            children: [
              Container(
                height: 372 + top,
                color: tileBg(item),
                alignment: Alignment.center,
                padding: EdgeInsets.only(top: top + 40),
                child: SizedBox(
                  width: 230,
                  height: 268,
                  child: Center(
                    child: Hero(
                      tag: 'art-${item.id}',
                      child: ItemArt(item: item, size: 200),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 20,
                top: top + 16,
                child: const BackBtn(glass: true, label: 'Back to closet'),
              ),
              Positioned(
                right: 20,
                top: top + 16,
                child: Row(
                  children: [
                    // pieces with a cutout from a straight photo can be tried on
                    if (item.image != null && item.notStraight == null && tryOnLayer(item.category, item.style) >= 0) ...[
                      IconBtn(Icons.accessibility_new_rounded, label: 'Try it on', glass: true, onTap: () => context.go('/tryon?ids=${item.id}')),
                      const SizedBox(width: 8),
                    ],
                    IconBtn(I.edit, label: 'Edit item', glass: true, onTap: () => context.go('/item/${item.id}/edit')),
                    const SizedBox(width: 8),
                    PopupMenuButton<String>(
                      tooltip: 'More options',
                      color: T.card,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      onSelected: (v) async {
                        if (v == 'edit') context.go('/item/${item.id}/edit');
                        if (v == 'photo') await addPhotoToItem(context, item);
                        if (v == 'wash') {
                          s.setInWash(item.id, !item.inWash);
                          if (context.mounted) context.toast(item.inWash ? 'In the wash — left out of outfit picks' : 'Back in rotation');
                        }
                        if (v == 'delete') {
                          final gone = s.deleteItem(item.id);
                          if (!context.mounted) return;
                          context.toast(
                            '${item.name} deleted',
                            undo: gone == null ? null : () => s.restoreItem(gone),
                            onGone: gone == null ? null : () => s.purgeImages([gone]),
                          );
                          Navigator.pop(context);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(children: [Icon(I.edit), SizedBox(width: 12), Text('Edit details')]),
                        ),
                        PopupMenuItem(
                          value: 'wash',
                          child: Row(
                            children: [
                              const Icon(Icons.local_laundry_service_outlined),
                              const SizedBox(width: 12),
                              Text(item.inWash ? 'Back from the wash' : 'In the wash'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'photo',
                          child: Row(children: [Icon(I.camera), SizedBox(width: 12), Text('New photo')]),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(I.trash, color: T.danger),
                              SizedBox(width: 12),
                              Text('Delete', style: TextStyle(color: T.danger)),
                            ],
                          ),
                        ),
                      ],
                      child: IgnorePointer(
                        child: IconBtn(I.more, label: 'More options', glass: true, onTap: () {}),
                      ),
                    ),
                  ],
                ),
              ),
              if (item.arriving) const Positioned(left: 20, bottom: 40, child: Pill('Arriving — add a photo when it comes', tone: Tone.accent)),
              if (item.inWash && !item.arriving)
                const Positioned(left: 20, bottom: 40, child: Pill('In the wash — left out of outfit picks', icon: Icons.local_laundry_service_outlined)),
            ],
          ),
          Transform.translate(
            offset: const Offset(0, -24),
            child: Container(
              decoration: BoxDecoration(
                color: T.card,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.name, style: T.d(26)),
                            const SizedBox(height: 4),
                            Text(
                              [
                                catInfo(item.category).label,
                                if (item.style != null) item.style!,
                                if (item.colours.isNotEmpty) item.colours.map((c) => c.name).join(', '),
                                if (item.patterned) 'patterned',
                              ].join(' · '),
                              style: T.smallMuted,
                            ),
                          ],
                        ),
                      ),
                      Swatches(item.colours.take(3).map((c) => c.hex).toList()),
                    ],
                  ),
                  if (item.image == null) ...[
                    const SizedBox(height: 16),
                    FCard(
                      color: T.accentSoft,
                      radius: 18,
                      onTap: () => addPhotoToItem(context, item),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(color: T.accent, borderRadius: BorderRadius.circular(14)),
                            child: const Icon(I.camera, color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.arriving ? 'Arrived? Add a photo' : 'Add a photo of it', style: T.b14.copyWith(color: T.accentInk)),
                                Text('Swap the outline for a real cutout', style: TextStyle(fontSize: 12, color: T.accentText)),
                              ],
                            ),
                          ),
                          Icon(I.chevron, color: T.accentText),
                        ],
                      ),
                    ),
                  ],
                  // a photo that is not straight: it cannot be tried on until there is a straight one
                  if (item.image != null && item.notStraight != null && tryOnLayer(item.category, item.style) >= 0) ...[
                    const SizedBox(height: 16),
                    FCard(
                      color: T.warnSoft,
                      radius: 18,
                      onTap: () => addPhotoToItem(context, item),
                      child: Row(
                        children: [
                          Icon(Icons.accessibility_new_rounded, color: T.warnInk),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("Can't be tried on yet", style: T.b14.copyWith(color: T.warnInk)),
                                Text('Its photo is not straight: ${item.notStraight}. Add a straight one — from the front, laid flat, or worn standing straight.', style: TextStyle(fontSize: 12, color: T.warnInk)),
                              ],
                            ),
                          ),
                          Icon(I.chevron, color: T.warnInk),
                        ],
                      ),
                    ),
                    // a strapless top laid flat looks folded: the person can say which it is
                    if (item.category == Category.top && straightIssueFor(item.straightIssues, Category.top, 'tube top') == null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Btn(
                          'It is a strapless top',
                          kind: BtnKind.link,
                          small: true,
                          onTap: () {
                            final s = context.storeRead, x = item.copy()..style = 'tube top';
                            s.putItems([x]);
                            s.syncLookPieces(x);
                            context.toast('${item.name} is a strapless top — it can be tried on');
                          },
                        ),
                      ),
                  ],
                  const SizedBox(height: 18),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _Stat('$worn', worn == 1 ? 'time worn' : 'times worn')),
                        const SizedBox(width: 10),
                        Expanded(child: _Stat(l == null ? '—' : (l == 0 ? 'Today' : plural(l, 'day')), 'since last wear')),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Stat(
                            item.price != null ? money(item.price! / (worn < 1 ? 1 : worn)) : '+',
                            item.price != null ? 'per wear' : 'add price',
                            onTap: item.price != null ? null : () => context.go('/item/${item.id}/edit?focus=price'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // a nudge: how far two more wears bring the cost of each wear down (when it visibly does)
                  if (item.price != null && !item.arriving && money(item.price! / (worn + 2)) != money(item.price! / (worn < 1 ? 1 : worn))) ...[
                    const SizedBox(height: 10),
                    Text('Two more wears bring it to ${money(item.price! / (worn + 2))} a wear.', style: T.tinyMuted),
                  ],
                  if (_lookAlikes(s, item) case final note?) ...[const SizedBox(height: 6), Text(note, style: T.tinyMuted)],
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Worn', style: T.tinyMuted),
                        for (final d in history.take(6)) Pill(_shortDate(d)),
                        if (history.length > 6) Pill('+${history.length - 6} more'),
                      ],
                    ),
                  ],
                  if (pairs.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(child: Text('Wear it with', style: T.h3)),
                        Pressable(
                          onTap: () => context.go('/builder?with=${item.id}'),
                          child: Text(
                            'Build outfit',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.accent),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    HScroll(
                      children: [
                        for (final p in pairs.take(6))
                          Tile(
                            width: 84,
                            height: 84,
                            radius: 16,
                            color: tileBg(p),
                            onTap: () => context.go('/item/${p.id}'),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: ItemArt(item: p, size: 58),
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (withIt.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text('Outfits with it', style: T.h3),
                    const SizedBox(height: 10),
                    HScroll(
                      gap: 10,
                      children: [
                        for (final o in withIt)
                          Pressable(
                            onTap: () => context.go('/why?ids=${o.pieces.map((p) => p.key).join(',')}'),
                            child: SizedBox(
                              width: 150,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Collage(pieces: o.pieces, height: 132, bg: tint(o.pieces.first.colour.hex, 0.88)),
                                  const SizedBox(height: 6),
                                  Text(relationLabel[o.relation]!, style: T.tinyMuted.copyWith(fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),
                  FCard(
                    border: Border.all(color: T.divider),
                    radius: 18,
                    onTap: () => openTab(context, 2),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(color: T.accentSoft, borderRadius: BorderRadius.circular(14)),
                          child: Icon(I.bag, color: T.accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Looks built around this', style: T.b14),
                              Text('See what you own and what to add', style: T.tinyMuted),
                            ],
                          ),
                        ),
                        Icon(I.chevron, color: T.muted),
                      ],
                    ),
                  ),
                  if (note != null) ...[const SizedBox(height: 14), Text(note, style: T.tinyMuted)],
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value, label;
  final VoidCallback? onTap;
  const _Stat(this.value, this.label, {this.onTap});
  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, label: onTap == null ? null : label, child: _box());
  Widget _box() => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: T.d(20)),
        ),
        Text(label, style: T.tinyMuted),
      ],
    ),
  );
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _shortDate(String iso) {
  final today = todayISO();
  if (iso == today) return 'Today';
  if (iso == addDays(today, -1)) return 'Yesterday';
  final d = parseISO(iso);
  return '${d.day} ${_months[d.month - 1]}';
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Plan an outfit with this piece: pick a day, then one of the outfits built around it.
void _planWith(BuildContext context, AppStore s, Item item) {
  final today = todayISO();
  var day = addDays(today, 1);
  showFSheet(
    context,
    (c) => StatefulBuilder(
      builder: (c, set) {
        final base = s.outfitContext;
        final ctx = base.copyWith(temp: s.weather?.dayOf(day)?.max ?? base.temp, rain: s.weather?.dayOf(day)?.rain ?? 0);
        final me = s.pieces.where((p) => p.key == item.id).firstOrNull;
        final options = me == null ? const <ScoredOutfit>[] : outfitsWith(me, s.available, ctx, 4);
        String label(String d) => d == today ? 'Today' : (d == addDays(today, 1) ? 'Tomorrow' : _days[parseISO(d).weekday - 1]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Plan the ${item.name.toLowerCase()}', style: T.h2),
            const SizedBox(height: 12),
            HScroll(
              children: [
                for (var k = 0; k < 7; k++)
                  FChip(
                    label(addDays(today, k)),
                    count: s.plans.containsKey(addDays(today, k)) ? '•' : null,
                    on: day == addDays(today, k),
                    onTap: () => set(() => day = addDays(today, k)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (options.isEmpty) Text('Add a few more clothes to build outfits with it.', style: T.smallMuted),
            for (final o in options) ...[
              FCard(
                border: Border.all(color: T.line),
                onTap: () {
                  s.setPlan(Plan(day, o.pieces.map((p) => p.key).toList(), ctx.occasion));
                  Navigator.pop(c);
                  context.toast('Planned for ${label(day).toLowerCase()}');
                },
                child: Row(
                  children: [
                    SizedBox(width: 110, child: Collage(pieces: o.pieces, height: 92)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            o.pieces.map((p) => p.name).join(' · '),
                            style: T.small.copyWith(fontWeight: FontWeight.w700),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(o.reasons.first.text, style: T.tinyMuted, maxLines: 2, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        );
      },
    ),
  );
}

/// "You have 2 other navy tops — this one is worn the least." (same kind, same main colour)
@visibleForTesting
String? lookAlikes(AppStore s, Item item) => _lookAlikes(s, item);

String? _lookAlikes(AppStore s, Item item) {
  if (item.colours.isEmpty) return null;
  final colour = item.colours.first.name;
  final others = s.items.where((i) => i.id != item.id && i.category == item.category && i.colours.isNotEmpty && i.colours.first.name == colour).toList();
  if (others.isEmpty) return null;
  final counts = s.wearCounts;
  final mine = counts[item.id] ?? 0;
  final theirs = others.map((i) => counts[i.id] ?? 0).toList();
  final kind = catInfo(item.category).plural.toLowerCase();
  final noun = item.category == Category.shoes
      ? (others.length == 1 ? 'pair of shoes' : 'pairs of shoes')
      : (others.length == 1 ? catInfo(item.category).label.toLowerCase() : kind);
  final what = '${others.length == 1 ? 'one other' : '${others.length} other'} ${colour.toLowerCase()} $noun';
  final rank = theirs.every((n) => mine < n)
      ? ' — this one is worn the least'
      : theirs.every((n) => mine > n)
      ? ' — this one is your favourite'
      : '';
  return 'You have $what$rank.';
}
