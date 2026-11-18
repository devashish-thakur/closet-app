part of '../import.dart';

// Add from photos: pick, watch the cutouts, review and save.

class FoundCard extends StatelessWidget {
  final Found f;
  final VoidCallback onChanged;
  const FoundCard({super.key, required this.f, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final note = cutoutNote(f.g.notes);
    final twin = similarItem(context.store.items, f.category, f.g.colours.map((c) => c.name).toList());
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: f.include ? 1 : 0.7,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: T.card,
          borderRadius: BorderRadius.circular(T.radius),
          border: Border.all(color: f.include ? T.accent : T.line2, width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              label: f.include ? 'Leave out ${f.name}' : 'Include ${f.name}',
              child: GestureDetector(
                onTap: () {
                  f.include = !f.include;
                  onChanged();
                },
                child: SizedBox(
                  width: 84,
                  height: 96,
                  child: Checker(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Image.memory(f.g.png, fit: BoxFit.contain, gaplessPlayback: true),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    initialValue: f.name,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                    onChanged: (v) => f.name = v,
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 40,
                    child: Select<Category>(
                      value: f.category,
                      values: Category.values,
                      label: (c) => catInfo(c).label,
                      onChanged: (c) {
                        f.category = c;
                        f.style = null; // (a style the person gave belongs to what it was: "strapless" is a top's)
                        onChanged();
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in f.g.colours.take(3))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(color: T.greyPill, borderRadius: BorderRadius.circular(99)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(color: hexColor(c.hex), shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                c.name,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.greyPillInk),
                              ),
                            ],
                          ),
                        ),
                      if (note != null) Pill(note, tone: Tone.warn),
                      // only straight photos can be tried on
                      if (f.notStraight != null) Pill('Not straight: no try-on', tone: Tone.warn),
                      if (twin != null) Pill('Looks like your ${twin.name.toLowerCase()}', tone: Tone.accent, icon: I.layers),
                    ],
                  ),
                  if (cutoutTip(f.g.notes) case final tip?) ...[const SizedBox(height: 6), Text(tip, style: T.tinyMuted)],
                  if (f.notStraight case final why?) ...[
                    const SizedBox(height: 6),
                    Text('It can go in your closet, but cannot be tried on: $why. For the try-on, use a straight photo of it.', style: T.tinyMuted),
                  ],
                  // a strapless top laid flat looks folded: the person can say which it is
                  if (f.category == Category.top && (isStrapless(f.style ?? f.g.style) || (f.notStraight != null && straightIssueFor(f.g.straightIssues, Category.top, 'tube top') == null)))
                    Btn(
                      isStrapless(f.style ?? f.g.style) ? 'Not strapless' : 'It is strapless',
                      kind: BtnKind.link,
                      small: true,
                      onTap: () {
                        f.style = isStrapless(f.style ?? f.g.style) ? 'tee' : 'tube top';
                        onChanged();
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: f.include ? T.accent : Colors.white,
                shape: BoxShape.circle,
                border: f.include ? null : Border.all(color: T.borderStrong, width: 1.5),
              ),
              child: f.include ? const Icon(I.check, size: 16, color: Colors.white) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final PhotoJob job;
  const _Thumb(this.job);
  bool get empty => job.status == 'done' && job.pieces == 0;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: job.status == 'done' ? (empty ? 'Photo: no clothes found' : 'Photo: ${plural(job.pieces, 'piece')} found') : 'Photo: ${job.status}',
      child: Container(
        width: 84,
        height: 108,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: job.status == 'error' ? T.danger : (empty ? T.borderStrong : T.accent), width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (job.thumb != null || job.bytes != null) Image.memory(job.thumb ?? job.bytes!, fit: BoxFit.cover, cacheWidth: 200, gaplessPlayback: true),
            if (job.status != 'done' || empty)
              Container(
                color: Color(empty ? 0xA6111114 : 0x73111114),
                alignment: Alignment.center,
                padding: const EdgeInsets.all(6),
                child: Text(
                  empty ? 'No clothes found' : (job.status == 'error' ? 'Failed' : (job.status == 'waiting' ? 'Waiting' : '${(job.fraction * 100).round()}%')),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              )
            else
              Positioned(
                right: 5,
                top: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: T.accent, borderRadius: BorderRadius.circular(99)),
                  child: Text(
                    '${job.pieces}',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<List<Uint8List>> _pick(BuildContext context, {bool camera = false}) async {
  final picker = ImagePicker();
  try {
    final files = camera
        ? [await picker.pickImage(source: ImageSource.camera)].whereType<XFile>().toList()
        : await picker.pickMultiImage(requestFullMetadata: false);
    return [for (final f in files) await f.readAsBytes()];
  } catch (e) {
    if (context.mounted) context.toast('Could not open your photos: $e');
    return [];
  }
}

class ImportPhotos extends StatefulWidget {
  /// Photos to start with (e.g. shared into the app); the picker adds more.
  final List<Uint8List> initial;

  /// Open the photo picker straight away (coming from onboarding).
  final bool autoPick;
  const ImportPhotos({super.key, this.initial = const [], this.autoPick = false});
  @override
  State<ImportPhotos> createState() => _ImportPhotosState();
}

/// The photo import queue lives outside the screen, so cutting out carries on while people
/// browse the app; the Closet shows its progress.
final importQueue = CutoutQueue();

class _ImportPhotosState extends State<ImportPhotos> {
  CutoutQueue get q => importQueue;
  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    q.addListener(_changed);
    if (widget.initial.isNotEmpty) q.add(widget.initial);
    _warm();
    if (widget.autoPick) WidgetsBinding.instance.addPostFrameCallback((_) => _add());
  }

  @override
  void dispose() {
    q.removeListener(_changed);
    q.dropEmpty(); // photos that gave nothing aren't worth showing next time
    super.dispose();
  }

  Future<void> _add() async {
    final photos = await _pick(context);
    if (photos.isNotEmpty) q.add(photos);
  }

  @override
  Widget build(BuildContext context) {
    final working = q.working;
    final n = q.found.where((f) => f.include).length;
    final error = q.jobs.where((j) => j.status == 'error').firstOrNull;
    return Screen(
      bottom: q.found.isEmpty
          ? null
          : ActionBar(
              children: [
                Expanded(
                  child: Btn(
                    q.busy ? 'Still working…' : (n == 0 ? 'Tap a cutout to add it' : 'Add ${plural(n, 'item')} to closet'),
                    block: true,
                    onTap: n == 0 || q.busy
                        ? null
                        : () async {
                            final store = context.storeRead;
                            final first = store.items.where((i) => i.image != null).isEmpty;
                            final k = await q.save(store, 'photo');
                            q.clear();
                            if (!context.mounted) return;
                            if (first) {
                              Navigator.of(context).pushReplacement(
                                PageRouteBuilder(
                                  pageBuilder: (_, a, _) => FadeTransition(opacity: a, child: const ClosetReady()),
                                  transitionDuration: const Duration(milliseconds: 350),
                                ),
                              );
                            } else {
                              context.toast('${plural(k, 'item')} added to your closet');
                              Navigator.pop(context);
                            }
                          },
                  ),
                ),
              ],
            ),
      children: [
        Row(
          children: [
            const BackBtn(label: 'Back to closet'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Add from photos', style: T.h2),
                  Text(q.jobs.isNotEmpty ? '${plural(q.jobs.length, 'photo')} selected' : 'Every piece in them is cut out for you', style: T.smallMuted),
                ],
              ),
            ),
          ],
        ),
        if (q.jobs.isNotEmpty)
          SizedBox(
            height: 108,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final j in q.jobs) ...[_Thumb(j), const SizedBox(width: 10)],
                Semantics(
                  button: true,
                  label: 'Add photos',
                  child: GestureDetector(
                    onTap: _add,
                    child: Container(
                      width: 84,
                      height: 108,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: T.borderStrong, width: 1.5),
                      ),
                      child: Icon(I.plus, color: T.muted, size: 26),
                    ),
                  ),
                ),
              ],
            ),
          ),
        const Banner2('Cut out on your phone — your photos never leave it', icon: I.lock),
        if (working != null) ScanningCard(job: working),
        if (error != null)
          Banner2(
            error.message ?? 'Failed',
            tone: Tone.warn,
            trailing: q.busy ? null : Btn('Try again', kind: BtnKind.link, onTap: q.retryFailed),
          ),
        if (!q.busy && q.jobs.any((j) => j.status == 'done' && j.pieces == 0))
          Banner2(
            'No clothes found in ${plural(q.jobs.where((j) => j.status == 'done' && j.pieces == 0).length, 'photo')} — '
            'it works best with one person and the whole outfit in frame.',
            tone: Tone.warn,
          ),
        if (q.jobs.isEmpty) ...[
          FCard(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Photos that work best', style: T.h3),
                const SizedBox(height: 6),
                for (final (icon, title, sub) in const [
                  (Icons.accessibility_new_rounded, 'Outfit photos and mirror selfies', 'Every piece you have on becomes its own item — stand straight, facing the camera'),
                  (Icons.dry_cleaning_outlined, 'Clothes laid flat or on a hanger', 'From the front, sleeves out, the whole piece in frame, on a plain background'),
                  (Icons.storefront_outlined, 'Screenshots from a store', 'Front views cut out cleanly'),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: T.accentSoft, borderRadius: BorderRadius.circular(12)),
                          child: Icon(icon, color: T.accent, size: 21),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              Text(sub, style: T.smallMuted),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                Text('Only straight photos can be tried on', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                const StraightPhotoGuide(),
                const SizedBox(height: 8),
                Text('The rest still go in your closet.', style: T.tinyMuted),
                const SizedBox(height: 10),
              ],
            ),
          ),
          Btn('Choose photos', block: true, icon: I.photo, onTap: _add),
        ],
        if (q.found.isNotEmpty) ...[
          Row(
            children: [
              Text('Found ${plural(q.found.length, 'piece')}', style: T.h3),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Tap a cutout to leave it out', style: T.smallMuted, textAlign: TextAlign.end, maxLines: 2),
              ),
            ],
          ),
          for (final (k, f) in q.found.indexed)
            FadeIn(
              key: ValueKey(f.key),
              index: k,
              child: FoundCard(
                f: f,
                onChanged: () {
                  q.persist();
                  setState(() {});
                },
              ),
            ),
        ],
      ],
    );
  }
}
