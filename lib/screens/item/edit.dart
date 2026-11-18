part of '../item.dart';

// Edit an item: photo, name, category, colours, occasions, seasons, pattern.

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
    if (png != null) {
      x.image = await s.putBlob(png, 'png');
      // whether it is straight follows its shape: erasing a stray bit can make it straight, erasing
      // a sleeve can make it not
      try {
        final m = await straightIssuesOfCutout(png, joints: x.joints, w: x.imageW, h: x.imageH);
        x.straightIssues = m.isEmpty ? null : m;
      } catch (e) {
        debugPrint('Could not check the edited cutout: $e');
      }
    }
    s.putItems([x]);
    s.syncLookPieces(x);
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
