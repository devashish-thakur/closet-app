part of '../outfits.dart';

// Saved outfits and their long-press menu.

class SavedView extends StatefulWidget {
  final Widget header;
  const SavedView({super.key, required this.header});
  @override
  State<SavedView> createState() => _SavedViewState();
}

class _SavedViewState extends State<SavedView> {
  String col = 'All';
  bool onYou = false; // show each outfit on the try-on photo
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
            children: [
              // see them all on you (with a try-on photo, and outfits that have real cutouts)
              if (s.tryOnBody != null && outfits.any((o) => _canTryOn(s, o)))
                FChip(
                  'On you',
                  on: onYou,
                  leading: Icon(Icons.accessibility_new_rounded, size: 16, color: onYou ? T.onPrimary : T.ink),
                  onTap: () => setState(() => onYou = !onYou),
                ),
              for (final c in cols) FChip(c == 'All' ? 'All · ${outfits.length}' : c, on: col == c, onTap: () => setState(() => col = c)),
            ],
          ),
        const LooksStrip(),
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
                              child: onYou && s.tryOnBody != null && _canTryOn(s, o)
                                  ? _OnYou(outfit: o, fallback: Collage(pieces: ps, height: 176, bg: ps.isNotEmpty ? tint(ps.first.colour.hex) : T.fill))
                                  : Collage(pieces: ps, height: 176, bg: ps.isNotEmpty ? tint(ps.first.colour.hex) : T.fill),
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
          // two saved outfits on you, side by side (needs real cutouts in both)
          if (s.outfits.where((x) => x.id != o.id && _canTryOn(s, x)).isNotEmpty && _canTryOn(s, o)) ...[
            const SizedBox(height: 10),
            Btn(
              'Compare on you with…',
              kind: BtnKind.ghost,
              block: true,
              icon: Icons.compare_rounded,
              onTap: () async {
                final other = await showFSheet<Outfit>(
                  c,
                  (c2) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Compare with', style: T.h2),
                      const SizedBox(height: 12),
                      for (final x in s.outfits.where((x) => x.id != o.id && _canTryOn(s, x)))
                        ListRow(title: x.name, subtitle: x.collection, chevron: true, onTap: () => Navigator.pop(c2, x)),
                    ],
                  ),
                );
                if (other == null || !c.mounted) return;
                Navigator.pop(c);
                if (!context.mounted) return;
                String ids(Outfit x) => x.itemIds.where((k) => s.item(k)?.image != null).join(',');
                context.go('/compare?a=${ids(o)}&b=${ids(other)}');
              },
            ),
          ],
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

/// Can an outfit be shown on the person: something worn on the body with a real cutout (not
/// only shoes or a bag), and none of its clothes from a photo that is not straight (it would be
/// left out, and the picture would show the person's own clothes in its place)?
bool _canTryOn(AppStore s, Outfit o) {
  final items = [for (final k in o.itemIds) ?s.item(k)];
  if (items.any((it) => it.notStraight != null)) return false;
  return items.any((it) => it.image != null && isClothesKind(tryOnLayer(it.category, it.style)));
}

/// A saved outfit on the try-on photo (made in the background; the collage shows meanwhile).
class _OnYou extends StatelessWidget {
  final Outfit outfit;
  final Widget fallback;
  const _OnYou({required this.outfit, required this.fallback});

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final body = s.tryOnBody!;
    final pieces = [
      for (final id in outfit.itemIds)
        if (s.item(id) case final it? when it.image != null) TryPiece.item(it, adjust: FitAdjust.of(s.settings, it.image!)),
    ];
    final plain = s.setting<bool>('tryOnPlain', false);
    final key = TryOnThumbs.keyOf(body, pieces, plain);
    Widget picture(Uint8List png) => ClipRRect(
      borderRadius: BorderRadius.circular(T.radius),
      child: Container(
        height: 176,
        color: T.fill,
        child: Semantics(
          image: true,
          label: '${outfit.name} on you',
          child: Image.memory(png, fit: BoxFit.cover, alignment: Alignment.topCenter, gaplessPlayback: true),
        ),
      ),
    );
    final ready = TryOnThumbs.instance.ready(key);
    if (ready != null) return picture(ready);
    return FutureBuilder<Uint8List?>(
      key: ValueKey(key),
      future: TryOnThumbs.instance.get('outfit:${outfit.id}', body, pieces, s.blob, plain: plain),
      builder: (context, snap) {
        if (snap.data != null) return picture(snap.data!);
        // still being made: the collage with a small spinner; could not be made: the collage
        if (snap.connectionState == ConnectionState.done) return fallback;
        return Stack(
          children: [
            fallback,
            const Positioned(right: 10, bottom: 10, child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
          ],
        );
      },
    );
  }
}
