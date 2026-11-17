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
import 'import.dart' show addPhotoToItem, cutoutNote;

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

class EditItem extends StatefulWidget {
  final String id;

  /// 'price' puts the cursor in the price field (from "add price").
  final String? focus;
  const EditItem({super.key, required this.id, this.focus});
  @override
  State<EditItem> createState() => _EditItemState();
}

class _EditItemState extends State<EditItem> {
  Item? it;
  final editor = GlobalKey<CutoutEditorState>();
  late final TextEditingController name, price;

  @override
  void dispose() {
    name.dispose();
    price.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    it = context.storeRead.item(widget.id)?.copy();
    name = TextEditingController(text: it?.name ?? '');
    price = TextEditingController(text: it?.price?.toString() ?? '');
  }

  Future<void> _save() async {
    final s = context.storeRead;
    final x = it!;
    x.name = name.text.trim().isEmpty ? x.name : name.text.trim();
    x.price = double.tryParse(price.text.replaceAll(RegExp(r'[^\d.]'), ''))?.round();
    final png = await editor.currentState?.export();
    if (png != null) x.image = await s.putBlob(png, 'png');
    s.putItems([x]);
    if (!mounted) return;
    context.toast('Saved');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final x = it;
    if (x == null) return const Screen(children: [BackBtn()]);
    List<String> tog(List<String> a, String v) => a.contains(v) ? a.where((e) => e != v).toList() : [...a, v];
    return Screen(
      bg: T.card,
      gap: 14,
      children: [
        Row(
          children: [
            Btn('Cancel', kind: BtnKind.link, color: T.muted, onTap: () => Navigator.pop(context)),
            const Expanded(
              child: Text(
                'Edit item',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            Btn('Save', kind: BtnKind.link, onTap: _save),
          ],
        ),
        if (x.image != null)
          CutoutEditor(key: editor, image: x.image!, src: x.srcCrop)
        else
          Tile(
            height: 200,
            color: tileBg(x),
            child: Silhouette(style: x.style, category: x.category, hex: x.colours.isNotEmpty ? x.colours.first.hex : '#888888', size: 150),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FieldLabel('Name'),
            TextField(controller: name),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Category'),
                  Select<Category>(
                    value: x.category,
                    values: Category.values,
                    label: (c) => catInfo(c).label,
                    onChanged: (c) => setState(() {
                      x.category = c;
                      x.style = stylesByCategory[c]!.first;
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Type'),
                  Select<String>(
                    value: x.style ?? stylesByCategory[x.category]!.first,
                    values: stylesByCategory[x.category]!,
                    label: (v) => v,
                    onChanged: (v) => setState(() => x.style = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FieldLabel('Price paid (${money(0).replaceAll('0', '').trim()})'),
                  TextField(
                    controller: price,
                    keyboardType: TextInputType.number,
                    autofocus: widget.focus == 'price',
                    scrollPadding: const EdgeInsets.only(bottom: 160),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Warmth'),
                  Select<int>(
                    value: x.warmth,
                    values: const [1, 2, 3],
                    label: (v) => const ['Light', 'Mid layer', 'Warm'][v - 1],
                    onChanged: (v) => setState(() => x.warmth = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Colours ',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.muted),
                  ),
                  TextSpan(
                    text: '· tap to remove, the first one leads',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: T.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, c) in x.colours.indexed)
                  FChip(
                    c.name,
                    leading: Swatch(c.hex, size: 18),
                    trailing: const Icon(I.close, size: 14),
                    onTap: () => setState(() => x.colours = [...x.colours]..removeAt(i)),
                  ),
                PopupMenuButton<NamedColour>(
                  tooltip: 'Add colour',
                  color: T.card,
                  onSelected: (p) => setState(() => x.colours = [...x.colours, colourInfoOf(colourOf(name: p.name, hex: p.hex, neutral: p.neutral), 0.2)]),
                  itemBuilder: (_) => [
                    for (final p in palette)
                      PopupMenuItem(
                        value: p,
                        child: Row(children: [Swatch(p.hex, size: 18), const SizedBox(width: 10), Text(p.name)]),
                      ),
                  ],
                  child: const IgnorePointer(child: FChip('+ Colour')),
                ),
              ],
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FieldLabel('Occasions'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in occasionsAll) FChip(o, soft: true, on: x.occasions.contains(o), onTap: () => setState(() => x.occasions = tog(x.occasions, o))),
              ],
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FieldLabel('Seasons'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in seasonsAll) FChip(o, soft: true, on: x.seasons.contains(o), onTap: () => setState(() => x.seasons = tog(x.seasons, o))),
              ],
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Patterned', style: T.b14),
                  Text('Stripes, checks or a print — outfits keep it to one pattern', style: T.tinyMuted),
                ],
              ),
            ),
            FSwitch(value: x.patterned, onChanged: (v) => setState(() => x.patterned = v), label: 'Patterned'),
          ],
        ),
        if (x.arriving)
          Btn(
            'It arrived',
            kind: BtnKind.ghost,
            block: true,
            onTap: () {
              setState(() => x.arriving = false);
              context.toast('Marked as arrived — add a photo for a real cutout');
            },
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ cutout brush editor
class CutoutEditor extends StatefulWidget {
  final String image;
  final String? src;
  const CutoutEditor({super.key, required this.image, this.src});
  @override
  State<CutoutEditor> createState() => CutoutEditorState();
}

class CutoutEditorState extends State<CutoutEditor> {
  Uint8List? rgba, srcRgba;
  int w = 0, h = 0;
  ui.Image? view;
  Uint8List? srcBytes;
  bool keep = false, compare = false, dirty = false, _rendering = false, _again = false;
  double brush = 28;
  final undo = <Uint8List>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = context.storeRead;
    final png = await s.blob(widget.image);
    if (png == null) return;
    final d = im.decodePng(png);
    if (d == null) return;
    final img = d.convert(numChannels: 4);
    w = img.width;
    h = img.height;
    rgba = Uint8List.fromList(img.getBytes(order: im.ChannelOrder.rgba));
    if (widget.src != null) {
      srcBytes = await s.blob(widget.src!);
      if (srcBytes != null) {
        var sd = im.decodeImage(srcBytes!);
        if (sd != null) {
          if (sd.width != w || sd.height != h) sd = im.copyResize(sd, width: w, height: h);
          srcRgba = Uint8List.fromList(sd.convert(numChannels: 4).getBytes(order: im.ChannelOrder.rgba));
        }
      }
    }
    await _render();
  }

  Future<void> _render() async {
    if (_rendering) {
      _again = true;
      return;
    }
    _rendering = true;
    do {
      _again = false;
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(Uint8List.fromList(rgba!), w, h, ui.PixelFormat.rgba8888, c.complete);
      final img = await c.future;
      if (!mounted) {
        img.dispose();
        return;
      }
      setState(() {
        view?.dispose();
        view = img;
      });
    } while (_again);
    _rendering = false;
  }

  Offset? _last; // previous point of the stroke, to fill in between pointer events

  /// Paint along the segment from the previous point, dabs no further apart than half the brush,
  /// so fast strokes leave no gaps.
  void _stroke(Offset local, Size box) {
    final from = _last ?? local;
    _last = local;
    final dist = (local - from).distance;
    final steps = math.max(1, (dist / (brush / 4)).ceil());
    for (var i = 1; i <= steps; i++) {
      _dab(Offset.lerp(from, local, i / steps)!, box);
    }
    dirty = true;
    _render();
  }

  void _dab(Offset local, Size box) {
    if (rgba == null) return;
    final k = w / box.width;
    final cx = local.dx * k, cy = local.dy * k, r = brush / 2 * k;
    final x0 = (cx - r).floor().clamp(0, w - 1), x1 = (cx + r).ceil().clamp(0, w - 1);
    final y0 = (cy - r).floor().clamp(0, h - 1), y1 = (cy + r).ceil().clamp(0, h - 1);
    final px = rgba!;
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        if ((x - cx) * (x - cx) + (y - cy) * (y - cy) > r * r) continue;
        final i = (y * w + x) * 4;
        if (!keep) {
          px[i + 3] = 0;
        } else if (srcRgba != null) {
          px[i] = srcRgba![i];
          px[i + 1] = srcRgba![i + 1];
          px[i + 2] = srcRgba![i + 2];
          px[i + 3] = 255;
        }
      }
    }
  }

  void _begin() {
    if (rgba == null) return;
    undo.add(Uint8List.fromList(rgba!));
    if (undo.length > 12) undo.removeAt(0);
  }

  /// The edited cutout as PNG, or null when nothing changed.
  Future<Uint8List?> export() async {
    if (!dirty || rgba == null) return null;
    return im.encodePng(im.Image.fromBytes(width: w, height: h, bytes: rgba!.buffer, numChannels: 4));
  }

  @override
  void dispose() {
    view?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 290,
          child: Checker(
            radius: 24,
            child: Center(
              child: view == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: AspectRatio(
                        aspectRatio: w / h,
                        child: compare && srcBytes != null
                            ? Image.memory(srcBytes!, fit: BoxFit.contain)
                            : LayoutBuilder(
                                builder: (context, c) {
                                  final size = Size(c.maxWidth, c.maxHeight);
                                  return Semantics(
                                    label: 'Cutout — drag to brush',
                                    // claims the pointer at once, so the page does not scroll while brushing
                                    child: RawGestureDetector(
                                      gestures: {
                                        _EagerPan: GestureRecognizerFactoryWithHandlers<_EagerPan>(() => _EagerPan(), (g) {
                                          g
                                            ..dragStartBehavior = DragStartBehavior.down
                                            ..onStart = (d) {
                                              _begin();
                                              _last = null;
                                              _stroke(d.localPosition, size);
                                            }
                                            ..onUpdate = (d) {
                                              _stroke(d.localPosition, size);
                                            }
                                            ..onEnd = (_) {
                                              _last = null;
                                            };
                                        }),
                                      },
                                      child: RawImage(image: view, fit: BoxFit.fill),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Btn(
                'Keep',
                small: true,
                block: true,
                kind: keep ? BtnKind.ink : BtnKind.ghost,
                onTap: widget.src == null ? null : () => setState(() => keep = true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Btn('Erase', small: true, block: true, kind: keep ? BtnKind.ghost : BtnKind.ink, onTap: () => setState(() => keep = false)),
            ),
            const SizedBox(width: 8),
            IconBtn(
              I.undo,
              label: 'Undo',
              onTap: () {
                if (undo.isEmpty) return;
                rgba = undo.removeLast();
                dirty = true;
                _render();
              },
            ),
            const SizedBox(width: 8),
            IconBtn(
              I.split,
              label: 'Compare with original photo',
              bg: compare ? T.accentSoft : null,
              onTap: widget.src == null ? null : () => setState(() => compare = !compare),
            ),
          ],
        ),
        Row(
          children: [
            Text('Brush', style: T.smallMuted),
            Expanded(
              child: Slider(value: brush, min: 8, max: 80, onChanged: (v) => setState(() => brush = v)),
            ),
          ],
        ),
        Text(
          keep ? 'Brush over parts of the garment that were cut away' : 'Brush over anything that is not the garment, like a thumb or a strap',
          style: T.tinyMuted,
        ),
      ],
    );
  }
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

/// A pan recognizer that wins the gesture arena as soon as the finger touches down.
class _EagerPan extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
