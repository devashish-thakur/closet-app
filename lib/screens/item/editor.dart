part of '../item.dart';

// The cutout brush editor (erase / restore).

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

/// A pan recognizer that wins the gesture arena as soon as the finger touches down.
class _EagerPan extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
