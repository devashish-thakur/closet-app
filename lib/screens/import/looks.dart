part of '../import.dart';

// Looks from a picture or a shop link: the clothes in it are separated (on the phone) and kept
// together as a look, which can be tried on or added to the closet piece by piece.

class AddLookScreen extends StatefulWidget {
  /// A link or picture to start with (shared into the app, or a shop product's picture).
  final String? link;
  final Uint8List? picture;

  /// A name for the look (a product's title), and whether to go straight to trying it on.
  final String? title;
  final bool tryOn;

  /// A shop product's kind: of the garments in its picture (a model wears more than the
  /// product), keep the one that is the product.
  final Category? only;
  final String? style; // that product's style (sneakers, belt, hat…)
  const AddLookScreen({super.key, this.link, this.picture, this.title, this.tryOn = false, this.only, this.style});
  @override
  State<AddLookScreen> createState() => _AddLookScreenState();
}

class _AddLookScreenState extends State<AddLookScreen> {
  final field = TextEditingController();
  String? busy; // what is happening now, in words
  double fraction = 0;
  String? error;
  PagePictures? page; // pictures to choose from
  Uri? pageUrl;
  int _ask = 0; // only the latest request may change the screen

  /// A look just made from one of the page's pictures that is not straight (none of its clothes
  /// can be tried on), and that picture: the page's other pictures are offered again, as one of
  /// them is often a straight front or flat view of the same piece.
  SavedLook? _crooked;
  String? _crookedPicture;

  @override
  void initState() {
    super.initState();
    if (widget.link != null) field.text = widget.link!;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.picture != null) {
        _cut(widget.picture!);
      } else if (widget.link != null) {
        _open();
      }
    });
  }

  @override
  void dispose() {
    _ask++;
    field.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    if (linkIn(t) == null) return context.toast('No link on the clipboard');
    setState(() => field.text = linkIn(t).toString());
    await _open();
  }

  Future<void> _open() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final url = linkIn(field.text);
    if (url == null) return setState(() => error = 'That does not look like a link');
    final ask = ++_ask;
    setState(() {
      busy = 'Opening ${siteName(url)}';
      fraction = 0;
      error = null;
      page = null;
      _crooked = null; // (a new link: the look from the last one stays as it is)
    });
    try {
      final (pics, bytes) = await fetchLink(url);
      if (!mounted || ask != _ask) return;
      pageUrl = url;
      if (bytes != null) return await _cut(bytes, link: url, title: widget.title);
      if (pics.images.length == 1) return await _usePicture(pics.images.first, pics, url);
      setState(() {
        page = pics;
        busy = null;
      });
    } on LinkImportError catch (e) {
      if (mounted && ask == _ask) _fail(e.message);
    } catch (e) {
      debugPrint('Opening the link failed: $e');
      if (mounted && ask == _ask) _fail(kIsWeb ? 'Links cannot be opened in the web version — save the picture and choose it instead' : 'Could not open that link');
    }
  }

  void _fail(String message) => setState(() {
    busy = null;
    error = message;
  });

  Future<void> _usePicture(String image, PagePictures pics, Uri url) async {
    final ask = ++_ask;
    // another picture instead of the crooked one: that look goes
    final crooked = _crooked;
    if (crooked != null) unawaited(context.storeRead.deleteLook(crooked.id));
    setState(() {
      busy = 'Getting the picture';
      fraction = 0;
      error = null;
      _crooked = null;
    });
    try {
      final bytes = await fetchPicture(image, page: url);
      if (!mounted || ask != _ask) return;
      await _cut(bytes, link: url, title: pics.title, picture: image, pics: pics);
    } on LinkImportError catch (e) {
      if (mounted && ask == _ask) _fail(e.message);
    }
  }

  Future<void> _choose() async {
    Uint8List bytes;
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      if (f == null) return;
      bytes = await f.readAsBytes();
    } catch (_) {
      if (mounted) context.toast('Could not open your photos');
      return;
    }
    if (mounted) await _cut(bytes);
  }

  /// Separate the clothes in a picture and keep them as a look. [picture], [pics]: the page
  /// picture it is, and the page's pictures (others are offered if it is not straight).
  Future<void> _cut(Uint8List bytes, {Uri? link, String? title, String? picture, PagePictures? pics}) async {
    final ask = ++_ask;
    final store = context.storeRead;
    final nav = Navigator.of(context);
    setState(() {
      busy = 'Starting';
      fraction = 0;
      error = null;
    });
    try {
      final r = await cutoutProcessor(
        bytes,
        onProgress: (stage, f) {
          if (mounted && ask == _ask) {
            setState(() {
              busy = stage;
              fraction = f;
            });
          }
        },
      );
      if (!mounted || ask != _ask) return;
      if (r.garments.isEmpty) {
        // a person was seen, but their clothes could not be told apart (far off, blurred)
        final unread = r.skipped.any((x) => x.startsWith('a person whose clothes'));
        return _fail(unread ? 'Could not tell the clothes apart in that picture — try a closer, sharper one of the outfit' : 'No clothes found in that picture — try one that shows the outfit clearly');
      }
      final look = await saveLook(store, r, link: link, title: title ?? widget.title, only: widget.only, style: widget.style);
      if (!mounted || ask != _ask) return;
      // straight to the try-on only with something it can fit; else the look says why not
      final wearable = look.pieces.any((p) => p.notStraight == null && tryOnLayer(p.category, p.style) >= 0);
      final crooked = !wearable && look.pieces.any((p) => p.notStraight != null);
      // not straight, and the page has other pictures: offer them (one is often a straight front
      // or flat view of the same piece), or keep this one as it is
      if (crooked && pics != null && picture != null && pics.images.length > 1) {
        return setState(() {
          busy = null;
          page = pics;
          _crooked = look;
          _crookedPicture = picture;
        });
      }
      if (widget.tryOn && crooked) {
        context.toast("This photo is not straight, so it can't be tried on — it is kept as a look");
      }
      unawaited(nav.pushReplacementNamed(widget.tryOn && wearable ? '/tryon?look=${look.id}' : '/looks/${look.id}'));
    } catch (e) {
      debugPrint('Making the look failed: $e');
      if (mounted && ask == _ask) _fail(cutoutErrorMessage(e, modelsReady: cutoutProcessor != CutoutEngine.instance.process || CutoutEngine.instance.ready));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pics = page;
    return Screen(
      children: [
        Row(
          children: [
            const BackBtn(),
            const SizedBox(width: 12),
            Expanded(child: Text('Look from a picture', style: T.h2)),
          ],
        ),
        Text(
          'Paste a link from Myntra, Nykaa, Amazon, Flipkart or Instagram, or choose any picture. The clothes in it are separated on your phone and kept as a look you can try on.',
          style: T.smallMuted,
        ),
        if (busy != null)
          FCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('$busy…', style: T.small.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                ProgressBar(fraction),
                const SizedBox(height: 10),
                Btn(
                  'Cancel',
                  kind: BtnKind.link,
                  onTap: () => setState(() {
                    _ask++;
                    busy = null;
                  }),
                ),
              ],
            ),
          )
        else ...[
          FCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FieldLabel('Link'),
                TextField(
                  controller: field,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _open(),
                  decoration: const InputDecoration(hintText: 'https://…'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Btn('Paste', kind: BtnKind.ghost, small: true, icon: Icons.content_paste_rounded, onTap: _paste),
                    const SizedBox(width: 10),
                    Expanded(child: Btn('Find the look', small: true, block: true, onTap: _open)),
                  ],
                ),
              ],
            ),
          ),
          if (error != null) Banner2(error!, tone: Tone.warn, icon: I.info),
          if (_crooked case final crooked?)
            Banner2(
              "That picture is not straight, so its clothes can't be tried on. Choose another one from the page — taken from the front, or laid flat.",
              tone: Tone.warn,
              icon: I.info,
              trailing: Btn(
                'Keep it',
                kind: BtnKind.link,
                small: true,
                onTap: () => Navigator.of(context).pushReplacementNamed('/looks/${crooked.id}'),
              ),
            ),
          if (pics != null) ...[
            Text(_crooked != null ? 'Another picture from the page' : 'Which picture shows the look?', style: T.h3),
            Grid2(
              children: [
                for (final url in pics.images)
                  if (url != _crookedPicture || _crooked == null)
                  Pressable(
                    onTap: () => _usePicture(url, pics, pageUrl!),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: AspectRatio(
                        aspectRatio: 3 / 4,
                        child: Image.network(
                          url,
                          fit: BoxFit.cover,
                          cacheWidth: 360,
                          errorBuilder: (_, _, _) => Container(
                            color: T.fill,
                            alignment: Alignment.center,
                            child: Icon(I.photo, color: T.muted),
                          ),
                          loadingBuilder: (c, child, p) => p == null ? child : Container(color: T.fill),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          ListGroup([ListRow(icon: I.photo, title: 'Choose a picture', subtitle: 'A saved photo or a screenshot', chevron: true, onTap: _choose)]),
        ],
      ],
    );
  }
}

/// Keep the garments the engine found in one picture as a look.
///
/// With [only], just the garments of that kind are kept (if there are any), as that kind.
///
/// [style]: the product's own style (a shop product's), used for what is kept.
Future<SavedLook> saveLook(AppStore store, CutoutResult r, {Uri? link, String? title, Category? only, String? style}) async {
  final pieces = <LookPiece>[];
  bool fits(CutoutGarment g) {
    final c = _labelToCat[g.label];
    // shoes, bags, belts and hats are found as separate objects ('item'), not as clothes
    return c == only || (only == Category.outer && c == Category.top) || ((only == Category.shoes || only == Category.accessory) && g.label == 'item');
  }

  final keep = only != null && r.garments.any(fits) ? r.garments.where(fits).toList() : r.garments;
  Category catOf(CutoutGarment g) => only != null && keep != r.garments ? only : (_labelToCat[g.label] ?? Category.top);
  // one accessory in the picture: the page's title can say what it is ("… jhumka earrings")
  final named = keep.where((g) => catOf(g) == Category.accessory).length == 1 && title != null ? accessoryKindFromTitle(title) : null;
  // one top, and the title names a strapless one ("… bandeau top"): it is worn across the chest
  final strapless = keep.where((g) => catOf(g) == Category.top).length == 1 && title != null && titleNamesStrapless(title);
  for (final g in keep) {
    final cat = catOf(g);
    final st = (cat == Category.top && strapless ? 'tube top' : null) ??
        (only != null && cat == only ? style : null) ??
        g.style ??
        (cat == Category.accessory ? named : null) ??
        _defaultStyle[cat];
    pieces.add(
      LookPiece(
        image: await store.putBlob(g.png, 'png'),
        srcCrop: await store.putBlob(g.src, 'jpg'),
        w: g.w,
        h: g.h,
        category: cat,
        // an accessory is named by its kind once known ("Gold earrings", not "Gold item")
        name: defaultName(cat, g.colours.map((c) => c.name).toList(), patterned: g.patterned, style: cat == Category.accessory ? st : g.style),
        style: st,
        colours: g.colours,
        patterned: g.patterned,
        joints: g.joints,
        straightIssues: g.straightIssues.isEmpty ? null : g.straightIssues,
      ),
    );
  }
  var name = (title ?? '').trim();
  if (name.length > 60) name = '${name.substring(0, 57).trimRight()}…';
  if (name.isEmpty) name = link != null ? 'Look from ${siteName(link)}' : 'Look from a picture';
  final look = SavedLook(id: uid(), createdAt: DateTime.now().millisecondsSinceEpoch, name: name, link: link?.toString(), photo: await store.putBlob(r.thumb, 'jpg'), pieces: pieces);
  store.putLook(look);
  return look;
}

/// One look: its picture, its pieces, try it on, add pieces to the closet.
class LookScreen extends StatelessWidget {
  final String id;
  const LookScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final look = s.look(id);
    if (look == null) {
      return Screen(
        children: [
          const Row(children: [BackBtn()]),
          const EmptyState(icon: I.layers, text: 'This look is no longer here.'),
        ],
      );
    }
    final link = look.link == null ? null : Uri.tryParse(look.link!);
    final wearable = look.pieces.where((p) => p.notStraight == null && tryOnLayer(p.category, p.style) >= 0).isNotEmpty;
    return Screen(
      bottom: ActionBar(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!wearable && look.pieces.any((p) => p.notStraight != null))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('Not straight photos: these pieces cannot be tried on', style: T.tinyMuted, textAlign: TextAlign.center),
                  ),
                Btn('Try it on', block: true, icon: Icons.accessibility_new_rounded, onTap: wearable ? () => context.go('/tryon?look=${look.id}') : null),
              ],
            ),
          ),
        ],
      ),
      children: [
        Row(
          children: [
            const BackBtn(),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(look.name, style: T.h2, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(plural(look.pieces.length, 'piece'), style: T.smallMuted),
                ],
              ),
            ),
            IconBtn(
              I.trash,
              label: 'Delete this look',
              onTap: () async {
                if (!await confirm(context, 'Delete this look?', 'Pieces you added to your closet stay there.')) return;
                if (!context.mounted) return;
                Navigator.of(context).pop();
                await s.deleteLook(look.id);
              },
            ),
          ],
        ),
        if (look.photo != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(T.radius),
            child: Container(
              color: T.fill,
              height: 300,
              child: BlobImage(look.photo!, fit: BoxFit.contain),
            ),
          ),
        if (link != null)
          ListGroup([
            ListRow(
              icon: I.external,
              title: 'Open on ${siteName(link)}',
              chevron: true,
              onTap: () async {
                final ok = await launchUrl(link, mode: LaunchMode.externalApplication).catchError((_) => false);
                if (!ok && context.mounted) context.toast('Could not open the page');
              },
            ),
          ]),
        Text('In this look', style: T.h3),
        Grid2(
          children: [
            for (final p in look.pieces)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Container(color: T.card, height: 170, padding: const EdgeInsets.all(10), alignment: Alignment.center, child: BlobImage(p.image, decodeWidth: 400)),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(p.category == Category.accessory && p.style != null ? 'Accessory · ${p.style}' : catInfo(p.category).label, style: T.tinyMuted),
                        if (p.notStraight != null && tryOnLayer(p.category, p.style) >= 0)
                          Text('Not straight — not tried on', style: T.tinyMuted.copyWith(color: T.warnInk)),
                        const SizedBox(height: 6),
                        // a strapless top laid flat looks folded: the person can say which it is
                        if (p.category == Category.top &&
                            (p.itemId == null || s.item(p.itemId!) == null) &&
                            (isStrapless(p.style) || (p.notStraight != null && straightIssueFor(p.straightIssues, Category.top, 'tube top') == null))) ...[
                          Btn(
                            isStrapless(p.style) ? 'Not strapless' : 'It is strapless',
                            small: true,
                            kind: BtnKind.ghost,
                            onTap: () {
                              p.style = isStrapless(p.style) ? 'tee' : 'tube top';
                              s.lookPieceChanged();
                            },
                          ),
                          const SizedBox(height: 6),
                        ],
                        // an accessory's kind decides where it is tried on; a picture alone does not say
                        if (p.category == Category.accessory && (p.itemId == null || s.item(p.itemId!) == null)) ...[
                          Btn(p.style == null ? 'What is it?' : 'Change kind', small: true, kind: p.style == null ? BtnKind.accent : BtnKind.ghost, onTap: () => _pickKind(context, s, p)),
                          const SizedBox(height: 6),
                        ],
                        if (p.itemId != null && s.item(p.itemId!) != null)
                          Btn('In your closet', small: true, kind: BtnKind.done, icon: I.check, onTap: () => context.go('/item/${p.itemId}'))
                        else
                          Btn(
                            'Add to closet',
                            small: true,
                            kind: BtnKind.ghost,
                            icon: I.plus,
                            onTap: () {
                              s.addLookPiece(look, p);
                              context.toast('${p.name} added to your closet');
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
        _Recreate(look: look),
      ],
    );
  }
}

/// What an accessory cut from a look is (a bag, a belt…), which decides where it is tried on.
void _pickKind(BuildContext context, AppStore s, LookPiece p) {
  const where = {
    'bag': 'Hangs from a hand',
    'belt': 'Round the waist',
    'scarf': 'From the neck',
    'hat': 'On the head',
    'necklace': 'At the neck',
    'earrings': 'At the ears',
    'bracelet': 'At the right wrist (a pair: one on each)',
    'watch': 'At the left wrist',
    'anklet': 'At the left ankle (a pair: one on each)',
    'ring': 'On the ring finger of the left hand',
    'jewellery': 'A necklace with its earrings, or told apart by its shape',
  };
  showFSheet(
    context,
    (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('What is it?', style: T.h2),
        const SizedBox(height: 4),
        Text('So it is put in the right place when you try the look on.', style: T.smallMuted),
        const SizedBox(height: 12),
        for (final k in stylesByCategory[Category.accessory]!)
          ListRow(
            title: k[0].toUpperCase() + k.substring(1),
            subtitle: where[k],
            trailing: p.style == k ? Icon(I.check, color: T.ink) : null,
            onTap: () {
              Navigator.pop(c);
              final names = p.colours.map((c) => c.name).toList();
              // a name the app gave it follows the new kind; one the person typed stays
              if (p.name == defaultName(p.category, names, patterned: p.patterned, style: p.style)) {
                p.name = defaultName(p.category, names, patterned: p.patterned, style: k);
              }
              p.style = k;
              s.lookPieceChanged();
            },
          ),
      ],
    ),
  );
}

/// "Recreate it with your closet": for each piece of the look, the closest piece you own.
class _Recreate extends StatelessWidget {
  final SavedLook look;
  const _Recreate({required this.look});

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final matches = recreateLook(look, s.items);
    final yours = matches.map((m) => m.item).whereType<Item>().toList();
    final products = s.catalog?.products ?? const <Product>[];
    final shop = {
      for (final m in matches)
        if (m.item == null) m.piece: closestProduct(m.piece, products),
    };
    if (yours.isEmpty && shop.values.every((p) => p == null)) return const SizedBox.shrink();
    final wearable = yours.where((it) => it.image != null && it.notStraight == null && tryOnLayer(it.category, it.style) >= 0).toList();
    Widget thumb(Widget child) => Container(
      width: 64,
      height: 72,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(14)),
      alignment: Alignment.center,
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text('Recreate it with your closet', style: T.h3),
        const SizedBox(height: 4),
        Text(
          yours.isEmpty
              ? 'Nothing in your closet is close yet — here is what would do it.'
              : (yours.length == matches.length ? 'You have something close to every piece.' : 'You have ${yours.length} of ${matches.length} — the rest is what you would need.'),
          style: T.smallMuted,
        ),
        const SizedBox(height: 10),
        FCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            children: [
              for (final m in matches)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      thumb(BlobImage(m.piece.image, decodeWidth: 160)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.arrow_forward_rounded, size: 18, color: T.muted),
                      ),
                      if (m.item != null)
                        Pressable(
                          onTap: () => context.go('/item/${m.item!.id}'),
                          child: thumb(ItemArt(item: m.item!, size: 56)),
                        )
                      else
                        thumb(Icon(Icons.help_outline_rounded, color: T.muted)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.item?.name ?? m.piece.name, style: T.b14, maxLines: 2, overflow: TextOverflow.ellipsis),
                            Text(m.how, style: T.tinyMuted),
                            if (shop[m.piece] case final p?)
                              Btn('Shop similar · ${money(p.offers.map((o) => o.price).reduce(math.min))}', kind: BtnKind.link, small: true, onTap: () => context.go('/product/${p.id}')),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (wearable.isNotEmpty) ...[
          const SizedBox(height: 10),
          Btn('Try your version on', kind: BtnKind.ghost, block: true, icon: Icons.accessibility_new_rounded, onTap: () => context.go('/tryon?ids=${wearable.map((it) => it.id).join(',')}')),
        ],
      ],
    );
  }
}

/// Saved looks as a strip, with a way to add one (for the Saved outfits view).
class LooksStrip extends StatelessWidget {
  const LooksStrip({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Looks from pictures', style: T.h3)),
            Btn('Add a look', kind: BtnKind.link, onTap: () => context.go('/looks')),
          ],
        ),
        if (s.looks.isEmpty)
          Pressable(
            onTap: () => context.go('/looks'),
            child: FCard(
              child: Row(
                children: [
                  Icon(Icons.add_link_rounded, color: T.accent),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Share a shop link or any outfit picture — see the pieces, and how it looks on you.', style: T.small)),
                ],
              ),
            ),
          )
        else
          HScroll(
            children: [
              for (final l in s.looks)
                Pressable(
                  onTap: () => context.go('/looks/${l.id}'),
                  child: SizedBox(
                    width: 132,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Container(
                            color: T.fill,
                            width: 132,
                            height: 168,
                            child: l.photo == null ? Icon(I.layers, color: T.muted) : BlobImage(l.photo!, fit: BoxFit.cover, decodeWidth: 300),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(l.name, style: T.b14, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(plural(l.pieces.length, 'piece'), style: T.tinyMuted),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
