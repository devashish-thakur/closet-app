part of '../outfits.dart';

// Why this outfit: the score, the reasons and the taste vote.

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
      s.setSetting('votes', {...votes, o.relation.name: ((votes[o.relation.name] ?? 0) + delta).clamp(-3, 3)});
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
            if (pieces.any((p) => p.item?.image != null)) ...[
              IconBtn(
                Icons.accessibility_new_rounded,
                label: 'Try it on',
                onTap: () => context.go('/tryon?ids=${pieces.where((p) => p.item?.image != null).map((p) => p.key).join(',')}'),
              ),
              const SizedBox(width: 8),
            ],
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
