part of '../import.dart';

// Shared import widgets: the scanning card, the first-run "closet ready" screen, the Closet banner.

/// The photo being cut out, with a scan line sweeping over it and the current step.
class ScanningCard extends StatefulWidget {
  final PhotoJob job;
  const ScanningCard({super.key, required this.job});
  @override
  State<ScanningCard> createState() => _ScanningCardState();
}

class _ScanningCardState extends State<ScanningCard> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.job;
    return FCard(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 96,
              height: 124,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (j.bytes != null) Image.memory(j.bytes!, fit: BoxFit.cover, cacheWidth: 240, gaplessPlayback: true),
                  Container(color: const Color(0x334F3BF0)),
                  AnimatedBuilder(
                    animation: c,
                    builder: (context, _) => Align(
                      alignment: Alignment(0, -1 + 2 * Curves.easeInOut.transform(c.value)),
                      child: Container(
                        height: 3,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          boxShadow: [BoxShadow(color: Color(0xCC8B7BFF), blurRadius: 12, spreadRadius: 2)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text('${j.stage}…', key: ValueKey(j.stage), style: T.b14),
                ),
                const SizedBox(height: 10),
                TweenAnimationBuilder<double>(
                  tween: Tween(end: j.fraction),
                  duration: const Duration(milliseconds: 400),
                  builder: (context, v, _) => ProgressBar(v),
                ),
                const SizedBox(height: 8),
                Text('${(j.fraction * 100).round()}% · on your phone, nothing uploaded', style: T.tinyMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown once, after the very first photos: what was found, and the way into outfits.
class ClosetReady extends StatelessWidget {
  const ClosetReady({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final cut = s.itemsNewestFirst.where((i) => i.image != null).toList();
    final outfits = generate(s.available, s.outfitContext).length;
    return Scaffold(
      backgroundColor: T.inverse,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              SizedBox(
                height: 230,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final (k, it) in cut.take(4).indexed)
                      FadeIn(
                        index: k * 2,
                        dy: 30,
                        child: Transform.translate(
                          offset: Offset((k - (cut.take(4).length - 1) / 2) * 62, k.isEven ? -8 : 10),
                          child: Transform.rotate(
                            angle: (k.isEven ? -1 : 1) * 0.07,
                            child: Tile(
                              width: 120,
                              height: 150,
                              radius: 24,
                              color: tileBg(it),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: ItemArt(item: it, size: 96),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              FadeIn(
                index: 6,
                child: Text(
                  'Your closet is ready',
                  textAlign: TextAlign.center,
                  style: T.d(30, color: Colors.white),
                ),
              ),
              const SizedBox(height: 10),
              FadeIn(
                index: 7,
                child: Text(
                  outfits > 0
                      ? '${plural(cut.length, 'piece')} cut out — that makes ${plural(outfits, 'outfit')} already.'
                      : '${plural(cut.length, 'piece')} cut out. Add a top and a bottom (or a dress) and outfits appear.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: T.onDark, fontSize: 15, height: 1.45),
                ),
              ),
              const Spacer(),
              Btn(
                outfits > 0 ? 'See my outfits' : 'Go to my closet',
                kind: BtnKind.accent,
                block: true,
                onTap: () => openTab(context, outfits > 0 ? 1 : 0, view: 0),
              ),
              const SizedBox(height: 6),
              Btn('Add more photos', kind: BtnKind.link, color: T.onDark, onTap: () => Navigator.of(context).pushReplacementNamed('/import')),
            ],
          ),
        ),
      ),
    );
  }
}

/// On the Closet: photos still being cut out, or pieces waiting to be reviewed.
class ImportBanner extends StatelessWidget {
  const ImportBanner({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: importQueue,
      builder: (context, _) {
        final q = importQueue;
        final w = q.working;
        final waiting = q.jobs.where((j) => j.status == 'waiting').length;
        if (w == null && q.found.isEmpty) return const SizedBox.shrink();
        final text = w != null
            ? 'Cutting out ${plural(waiting + 1, 'photo')}… ${(w.fraction * 100).round()}%'
            : '${plural(q.found.length, 'piece')} ready to review';
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: FCard(
            color: T.accentSoft,
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: () => context.go('/import'),
            child: Row(
              children: [
                if (w != null) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)) else Icon(I.check, color: T.accentInk),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T.accentInk),
                  ),
                ),
                Icon(I.chevron, color: T.accentText),
              ],
            ),
          ),
        );
      },
    );
  }
}
