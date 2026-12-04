import 'package:material_ui/material_ui.dart';

import '../engine/colors.dart';
import '../logic/shop.dart' show money;
import '../models.dart';
import '../nav.dart';
import 'import.dart' show ImportBanner, importQueue;
import '../ui/theme.dart';
import '../ui/widgets.dart';

String _greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
}

String wornText(int count, int? last) {
  if (count == 0) return 'Not worn yet';
  if (last != null && last >= 60) return 'Not worn in ${(last / 30).round()} months';
  return 'Worn ${plural(count, 'time')}';
}

class ItemTile extends StatelessWidget {
  final Item item;
  final String? meta;
  final (String, Tone)? tag;

  /// Selection mode (closet bulk actions): null = not selecting.
  final bool? selected;
  final VoidCallback? onSelect;
  const ItemTile({super.key, required this.item, this.meta, this.tag, this.selected, this.onSelect});
  @override
  Widget build(BuildContext context) {
    final tap = selected != null ? onSelect : () => context.go('/item/${item.id}');
    // one node for screen readers: what it is, its actions, and (only while selecting) whether it's picked
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: [item.name, ?meta, ?tag?.$1].join(', '),
      selected: selected,
      onTap: tap,
      onLongPress: onSelect,
      onLongPressHint: onSelect == null || selected != null ? null : 'select several',
      child: Pressable(
        onTap: tap,
        onLongPress: onSelect,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tile(
              height: 176,
              color: tileBg(item),
              border: selected == true ? Border.all(color: T.accent, width: 2.5) : null,
              overlays: [
                if (tag != null) Positioned(left: 10, top: 10, child: Pill(tag!.$1, tone: tag!.$2)),
                if (selected != null)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: selected! ? T.accent : Colors.white,
                        shape: BoxShape.circle,
                        border: selected! ? null : Border.all(color: T.borderStrong, width: 1.5),
                      ),
                      child: selected! ? const Icon(I.check, size: 16, color: Colors.white) : null,
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Hero(
                  tag: 'art-${item.id}',
                  child: ItemArt(item: item, size: 150),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (meta != null) Text(meta!, style: T.tinyMuted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void showAddSheet(BuildContext context) => showFSheet(
  context,
  (c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Add clothes', style: T.h2),
      const SizedBox(height: 12),
      ListRow(
        icon: I.photo,
        title: 'From your photos',
        subtitle: 'Outfit pics — every piece is cut out',
        chevron: true,
        onTap: () {
          Navigator.pop(c);
          context.go('/import');
        },
      ),
      ListRow(
        icon: I.camera,
        title: 'Take a photo',
        subtitle: 'Lay one piece flat and snap it',
        chevron: true,
        onTap: () {
          Navigator.pop(c);
          context.go('/scan');
        },
      ),
      ListRow(
        icon: Icons.add_link_rounded,
        title: 'From a link or a picture',
        subtitle: 'A shop page or any outfit — kept as a look to try on',
        chevron: true,
        onTap: () {
          Navigator.pop(c);
          context.go('/looks');
        },
      ),
    ],
  ),
);

class ClosetTab extends StatefulWidget {
  const ClosetTab({super.key});
  @override
  State<ClosetTab> createState() => _ClosetTabState();
}

const _sorts = ['Newest', 'Most worn', 'Least worn', 'Cost per wear', 'Colour'];

class _ClosetTabState extends State<ClosetTab> {
  Category? cat;
  String sort = 'Newest';
  Set<String>? sel; // null when not selecting

  void _toggle(String id) => setState(() {
    final x = sel ?? <String>{};
    x.contains(id) ? x.remove(id) : x.add(id);
    sel = x.isEmpty ? null : x;
  });

  void _bulkWash(bool v) {
    final s = context.storeRead, ids = sel!.toList();
    final before = {for (final id in ids) id: s.item(id)?.inWash ?? false};
    for (final id in ids) {
      s.setInWash(id, v);
    }
    setState(() => sel = null);
    context.toast(
      v ? '${plural(ids.length, 'piece')} in the wash' : '${plural(ids.length, 'piece')} back in rotation',
      undo: () {
        before.forEach(s.setInWash);
      },
    );
  }

  void _bulkDelete() {
    final s = context.storeRead;
    final gone = [for (final id in sel!) s.deleteItem(id)].whereType<Item>().toList();
    setState(() => sel = null);
    context.toast('${plural(gone.length, 'piece')} deleted', undo: () => s.putItems(gone), onGone: () => s.purgeImages(gone));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final items = s.itemsNewestFirst;
    final last = s.lastWorn, counts = s.wearCounts;
    if (cat != null && !items.any((i) => i.category == cat)) cat = null; // its last piece was removed
    final shown = cat == null ? [...items] : items.where((i) => i.category == cat).toList();
    if (sort == 'Most worn') shown.sort((a, b) => (counts[b.id] ?? 0) - (counts[a.id] ?? 0));
    if (sort == 'Least worn') shown.sort((a, b) => (counts[a.id] ?? 0) - (counts[b.id] ?? 0));
    // what each wear has cost so far (highest first: the pieces most worth wearing more); unpriced last
    double cpw(Item i) => i.price == null ? -1 : i.price! / ((counts[i.id] ?? 0) < 1 ? 1 : counts[i.id]!);
    if (sort == 'Cost per wear') shown.sort((a, b) => cpw(b).compareTo(cpw(a)));
    if (sort == 'Colour') {
      int rank(Item i) => i.colours.isEmpty ? 99 : palette.indexWhere((p) => p.name == i.colours.first.name);
      shown.sort((a, b) => rank(a) - rank(b));
    }
    final cats = categories.where((c) => items.any((i) => i.category == c.id)).toList();
    final name = s.name;
    final selecting = sel != null;
    final allWashed = selecting && sel!.every((id) => s.item(id)?.inWash ?? false);
    return ListenableBuilder(
      listenable: importQueue,
      builder: (context, _) => Screen(
        bottom: !selecting
            ? null
            : ActionBar(
                children: [
                  IconBtn(I.close, label: 'Cancel selection', onTap: () => setState(() => sel = null)),
                  Expanded(
                    flex: 2,
                    child: Text('${sel!.length} selected', style: T.b15, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  Flexible(
                    flex: 3,
                    child: Btn(allWashed ? 'Back from wash' : 'In the wash', small: true, kind: BtnKind.ghost, onTap: () => _bulkWash(!allWashed)),
                  ),
                  Flexible(
                    flex: 2,
                    child: Btn('Delete', small: true, kind: BtnKind.danger, onTap: _bulkDelete),
                  ),
                ],
              ),
        fab: selecting
            ? null
            : FloatingActionButton(
                heroTag: null,
                onPressed: () => showAddSheet(context),
                backgroundColor: T.accent,
                foregroundColor: Colors.white,
                shape: const CircleBorder(),
                tooltip: 'Add clothes',
                child: const Icon(I.plus, size: 28),
              ),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 100),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_greeting()}${name.isNotEmpty ? ', $name' : ''}', style: T.smallMuted.copyWith(fontWeight: FontWeight.w500)),
                    Text('My closet', style: T.h1),
                  ],
                ),
              ),
              IconBtn(I.search, label: 'Search closet', onTap: () => context.go('/search')),
              const SizedBox(width: 8),
              IconBtn(
                I.user,
                label: 'Profile',
                bg: T.accent,
                onTap: () => shellTab.value = 3,
                child: Text(
                  (name.isEmpty ? 'Me' : name).substring(0, 1).toUpperCase(),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16),
                ),
              ),
            ],
          ),
          if (importQueue.working != null || importQueue.found.isNotEmpty) const ImportBanner(),
          if (items.any((i) => i.notes.contains('sample item')))
            FCard(
              radius: 18,
              color: T.warnSoft,
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome_outlined, color: T.warnInk, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items.any((i) => i.image != null) ? 'Sample clothes are still here' : 'These are sample clothes',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.warnInk),
                        ),
                        Text('Add your own, then clear these out', style: TextStyle(fontSize: 12, color: T.warnInk)),
                      ],
                    ),
                  ),
                  Btn(
                    'Remove',
                    kind: BtnKind.link,
                    color: T.warnInk,
                    onTap: () {
                      final st = context.storeRead;
                      final gone = [for (final it in st.items.where((i) => i.notes.contains('sample item')).toList()) st.deleteItem(it.id)]
                          .whereType<Item>()
                          .toList();
                      context.toast('${plural(gone.length, 'sample')} removed', undo: () => st.putItems(gone), onGone: () => st.purgeImages(gone));
                    },
                  ),
                ],
              ),
            ),
          if (items.any((i) => i.inWash))
            Banner2(
              '${plural(items.where((i) => i.inWash).length, 'piece')} in the wash — left out of outfit picks',
              tone: Tone.accent,
              icon: Icons.local_laundry_service_outlined,
              trailing: Btn(
                'All clean',
                kind: BtnKind.link,
                small: true,
                onTap: () {
                  final st = context.storeRead;
                  final washed = st.items.where((i) => i.inWash).map((i) => i.id).toList();
                  for (final id in washed) {
                    st.setInWash(id, false);
                  }
                  context.toast(
                    '${plural(washed.length, 'piece')} back in rotation',
                    undo: () {
                      for (final id in washed) {
                        st.setInWash(id, true);
                      }
                    },
                  );
                },
              ),
            ),
          if (items.isNotEmpty)
            FCard(
              color: T.inverse,
              padding: const EdgeInsets.all(16),
              onTap: () => context.go('/import'),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: T.accent, borderRadius: BorderRadius.circular(16)),
                    child: const Icon(I.photo, color: Colors.white, size: 26),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add from your photos',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        SizedBox(height: 3),
                        Text('Pick outfit pics — every piece is cut out for you', style: TextStyle(fontSize: 13, color: Color(0xFFC9C9D1), height: 1.35)),
                      ],
                    ),
                  ),
                  const Icon(I.chevron, color: Colors.white),
                ],
              ),
            ),
          if (items.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: HScroll(
                    children: [
                      FChip('All', count: '${items.length}', on: cat == null, onTap: () => setState(() => cat = null)),
                      for (final c in cats)
                        FChip(c.plural, count: '${items.where((i) => i.category == c.id).length}', on: cat == c.id, onTap: () => setState(() => cat = c.id)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  tooltip: 'Sort',
                  color: T.card,
                  initialValue: sort,
                  onSelected: (v) => setState(() => sort = v),
                  itemBuilder: (_) => [for (final x in _sorts) CheckedPopupMenuItem(value: x, checked: x == sort, child: Text(x))],
                  child: const IgnorePointer(child: IconBtn(Icons.swap_vert_rounded, label: 'Sort', size: 38)),
                ),
              ],
            ),
          if (items.isEmpty)
            EmptyState(
              icon: I.hanger,
              title: 'Your closet is empty',
              text: 'Add a few outfit photos and every piece will show up here.',
              action: Btn('Choose photos', onTap: () => context.go('/import')),
            )
          else
            ...grid2Rows(rowGap: 0, [
              for (final (k, it) in shown.indexed)
                FadeIn(
                  key: ValueKey('${it.id}-$cat-$sort'),
                  index: k,
                  child: ItemTile(
                    item: it,
                    selected: selecting ? sel!.contains(it.id) : null,
                    onSelect: () => _toggle(it.id),
                    meta: sort == 'Cost per wear' && it.price != null && (counts[it.id] ?? 0) > 0
                        ? '${money(it.price! / ((counts[it.id] ?? 0) < 1 ? 1 : counts[it.id]!))} per wear'
                        : wornText(counts[it.id] ?? 0, last[it.id]),
                    tag: it.arriving
                        ? ('Arriving', Tone.accent)
                        : (it.inWash ? ('In the wash', Tone.grey) : ((last[it.id] ?? 0) >= 60 ? ('Rediscover', Tone.warn) : null)),
                  ),
                ),
            ]),
        ],
      ),
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String q = '';
  final cats = <Category>{};
  final cols = <String>{};
  bool idle = false, patterned = false, washing = false;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final items = s.itemsNewestFirst;
    final last = s.lastWorn, counts = s.wearCounts;
    final present = palette.where((p) => items.any((i) => i.colours.any((c) => c.name == p.name))).toList();
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final results = items.where((it) {
      final text =
          '${it.name} ${it.style ?? ''} ${it.category.name} ${it.colours.map((c) => c.name).join(' ')} ${it.occasions.join(' ')} ${it.seasons.join(' ')}${it.patterned ? ' patterned print' : ''}'
              .toLowerCase();
      if (!words.every((w) => searchTerms(w).any(text.contains))) return false;
      if (cats.isNotEmpty && !cats.contains(it.category)) return false;
      if (cols.isNotEmpty && !it.colours.any((c) => cols.contains(c.name))) return false;
      if (idle && (last[it.id] ?? 999) < 30) return false;
      if (patterned && !it.patterned) return false;
      if (washing && !it.inWash) return false;
      return true;
    }).toList();
    return Screen(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => q = v),
                decoration: InputDecoration(
                  hintText: 'Try “blue”, “jeans” or “office”',
                  prefixIcon: Icon(I.search, color: T.muted),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: T.accent, width: 1.5),
                  ),
                ),
              ),
            ),
            Btn('Cancel', kind: BtnKind.link, onTap: () => Navigator.pop(context)),
          ],
        ),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in categories)
                    FChip(c.plural, on: cats.contains(c.id), onTap: () => setState(() => cats.contains(c.id) ? cats.remove(c.id) : cats.add(c.id))),
                  FChip('Patterned', soft: true, on: patterned, onTap: () => setState(() => patterned = !patterned)),
                  FChip('In the wash', soft: true, on: washing, onTap: () => setState(() => washing = !washing)),
                ],
              ),
              if (present.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final p in present)
                      Semantics(
                        label: p.name,
                        selected: cols.contains(p.name),
                        button: true,
                        child: GestureDetector(
                          onTap: () => setState(() => cols.contains(p.name) ? cols.remove(p.name) : cols.add(p.name)),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: hexColor(p.hex),
                              shape: BoxShape.circle,
                              border: Border.all(color: T.card, width: 2),
                              boxShadow: [BoxShadow(color: cols.contains(p.name) ? T.accent : T.borderStrong, spreadRadius: cols.contains(p.name) ? 2.5 : 1)],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Not worn in 30+ days', style: T.b14),
                        Text('Find pieces you forgot about', style: T.tinyMuted),
                      ],
                    ),
                  ),
                  FSwitch(value: idle, onChanged: (v) => setState(() => idle = v), label: 'Not worn in 30+ days'),
                ],
              ),
            ],
          ),
        ),
        Text(plural(results.length, 'item'), style: T.smallMuted),
        if (results.isEmpty && items.isNotEmpty)
          EmptyState(
            icon: I.search,
            title: 'Nothing matches',
            text: q.trim().isNotEmpty ? 'Try a colour like “blue” or a kind like “jeans”.' : 'No piece fits all of these filters.',
            action: cats.isEmpty && cols.isEmpty && !idle && !patterned && !washing
                ? null
                : Btn(
                    'Clear filters',
                    kind: BtnKind.ghost,
                    onTap: () => setState(() {
                      cats.clear();
                      cols.clear();
                      idle = patterned = washing = false;
                    }),
                  ),
          ),
        ...grid2Rows(rowGap: 0, [for (final it in results) ItemTile(item: it, meta: wornText(counts[it.id] ?? 0, last[it.id]))]),
      ],
    );
  }
}

/// A search word and what it should also find: colour families ("blue" finds navy and denim),
/// everyday names for kinds of clothes ("pants" finds jeans and chinos), and singular forms.
List<String> searchTerms(String w) {
  const families = {
    'blue': ['blue', 'navy', 'denim', 'teal'],
    'green': ['green', 'olive', 'mint', 'teal'],
    'red': ['red', 'burgundy', 'rust'],
    'brown': ['brown', 'camel', 'rust'],
    'tan': ['camel', 'beige', 'tan'],
    'grey': ['grey', 'charcoal'],
    'gray': ['grey', 'charcoal'],
    'white': ['white', 'cream'],
    'neutral': ['black', 'charcoal', 'grey', 'white', 'cream', 'beige', 'camel', 'navy'],
    'pink': ['pink', 'blush'],
    'purple': ['purple', 'lavender'],
    'yellow': ['yellow', 'mustard'],
    'pants': ['trousers', 'jeans', 'chinos', 'pants'],
    'trousers': ['trousers', 'jeans', 'chinos', 'pants'],
    't-shirt': ['tee', 't-shirt'],
    'tshirt': ['tee', 't-shirt'],
    'top': ['top', 'tee', 'shirt', 'polo', 'blouse', 'kurta', 'sweater'],
    'kurti': ['kurta'],
    'shoe': ['shoes', 'sneaker', 'loafer', 'boot', 'sandal', 'heel'],
    'jacket': ['jacket', 'outer', 'coat', 'blazer'],
    'coat': ['coat', 'jacket', 'outer'],
    'bag': ['bag', 'tote', 'backpack', 'clutch'],
    'work': ['office'],
    'party': ['evenings out'],
    'summer': ['summer'],
    'winter': ['winter'],
  };
  final singular = w.length > 4 && w.endsWith('ies')
      ? '${w.substring(0, w.length - 3)}y' // accessories → accessory
      : w.length > 4 && RegExp(r'(ses|ches|shes|xes)$').hasMatch(w)
      ? w.substring(0, w.length - 2) // dresses → dress, watches → watch
      : w.length > 3 && w.endsWith('s') && !w.endsWith('ss')
      ? w.substring(0, w.length - 1)
      : w;
  return {w, singular, ...?families[w], ...?families[singular]}.toList();
}
