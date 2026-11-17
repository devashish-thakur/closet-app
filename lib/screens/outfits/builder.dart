part of '../outfits.dart';

// Build an outfit by hand.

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
            // see the outfit on you, as it comes together
            if (chosen.any((p) => p.item?.image != null)) ...[
              IconBtn(
                Icons.accessibility_new_rounded,
                label: 'Try it on',
                onTap: () => context.go('/tryon?ids=${chosen.where((p) => p.item?.image != null).map((p) => p.key).join(',')}'),
              ),
              const SizedBox(width: 8),
            ],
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
