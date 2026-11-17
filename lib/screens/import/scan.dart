part of '../import.dart';

// Take a photo: camera with a framing guide.

/// Camera with a framing guide; falls back to the system camera / gallery when it is unavailable.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  final q = CutoutQueue();
  CameraController? cam;
  bool? camOk;
  bool outfitMode = false;
  final _told = <PhotoJob>{}; // jobs whose failure or empty result was already reported

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    q.addListener(_queueChanged);
    _initCamera();
    _warm();
  }

  void _queueChanged() {
    if (!mounted) return;
    setState(() {});
    // say when a photo failed or had nothing in it (otherwise the camera just comes back)
    for (final j in q.jobs) {
      if (_told.contains(j)) continue;
      if (j.status == 'error') {
        _told.add(j);
        context.toast(j.message ?? 'Could not cut out that photo');
      } else if (j.status == 'done' && j.pieces == 0) {
        _told.add(j);
        context.toast('No clothes found — lay the piece flat and fill the frame');
      }
    }
  }

  /// The camera has to be let go when the app goes to the background and opened again after.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = cam;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (c != null) {
        setState(() => cam = null);
        c.dispose();
      }
    } else if (state == AppLifecycleState.resumed && cam == null && camOk != false) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw Exception('no camera');
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        cam = c;
        camOk = true;
      });
    } catch (_) {
      if (mounted) setState(() => camOk = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cam?.dispose();
    q.dispose();
    super.dispose();
  }

  Future<void> _shoot() async {
    final c = cam;
    if (c == null || !c.value.isInitialized) {
      final photos = await _pick(context, camera: true);
      if (photos.isNotEmpty) q.add(photos);
      return;
    }
    try {
      final f = await c.takePicture();
      q.add([await f.readAsBytes()]);
    } catch (e) {
      if (mounted) context.toast('Could not take the photo');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (q.found.isNotEmpty || q.working != null) {
      final n = q.found.where((f) => f.include).length;
      final working = q.working;
      return Screen(
        bottom: ActionBar(
          children: [
            Btn('Retake', kind: BtnKind.ghost, onTap: working != null ? null : () => setState(() => q.found.clear())),
            Expanded(
              child: Btn(
                working != null ? 'Still working…' : (n == 0 ? 'Tap a cutout to add it' : 'Add $n to closet'),
                block: true,
                onTap: n == 0 || working != null
                    ? null
                    : () async {
                        final k = await q.save(context.storeRead, 'scan');
                        if (!context.mounted) return;
                        context.toast('${plural(k, 'item')} added');
                        Navigator.pop(context);
                      },
              ),
            ),
          ],
        ),
        children: [
          Row(
            children: [
              Expanded(child: Text('New items', style: T.h2)),
              Btn('Close', kind: BtnKind.link, onTap: () => Navigator.pop(context)),
            ],
          ),
          if (working != null) ScanningCard(job: working),
          for (final (k, f) in q.found.indexed)
            FadeIn(
              key: ValueKey(f.key),
              index: k,
              child: FoundCard(f: f, onChanged: () => setState(() {})),
            ),
        ],
      );
    }
    final pad = MediaQuery.of(context).padding;
    return Scaffold(
      backgroundColor: T.inverse,
      body: Stack(
        children: [
          Positioned.fill(
            child: cam != null && cam!.value.isInitialized
                ? FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(width: cam!.value.previewSize?.height ?? 1080, height: cam!.value.previewSize?.width ?? 1920, child: CameraPreview(cam!)),
                  )
                : const SizedBox(),
          ),
          Positioned(
            left: 20,
            right: 20,
            top: pad.top + 16,
            child: Row(
              children: [
                IconBtn(I.close, label: 'Close camera', bg: const Color(0x73000000), fg: Colors.white, onTap: () => Navigator.pop(context)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(99)),
                  child: Row(
                    children: [
                      for (final (m, label) in [(false, 'Single item'), (true, 'Outfit photo')])
                        Pressable(
                          selected: outfitMode == m,
                          onTap: () => setState(() => outfitMode = m),
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: outfitMode == m ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(99)),
                            child: Text(
                              label,
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: outfitMode == m ? T.ink : Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Spacer(),
                const SizedBox(width: 44),
              ],
            ),
          ),
          // framing corners
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, c) {
                final l = c.maxWidth * 0.13, t = c.maxHeight * 0.22, b = c.maxHeight * 0.34;
                return Stack(
                  children: [
                    for (final (x, y) in [(0, 0), (1, 0), (0, 1), (1, 1)])
                      Positioned(
                        left: x == 0 ? l : null,
                        right: x == 1 ? l : null,
                        top: y == 0 ? t : null,
                        bottom: y == 1 ? b : null,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            border: Border(
                              left: x == 0 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                              right: x == 1 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                              top: y == 0 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                              bottom: y == 1 ? const BorderSide(color: Colors.white, width: 4) : BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 230 + pad.bottom,
            child: Text(
              camOk == false
                  ? 'Camera not available — tap the shutter to use the system camera'
                  : (outfitMode ? 'Stand back so the whole outfit is in view' : 'Lay it flat on a plain surface and fill the frame'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              height: 200 + pad.bottom,
              color: T.inverse,
              padding: EdgeInsets.fromLTRB(44, 0, 44, pad.bottom + 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    button: true,
                    label: 'Choose from photos',
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pushReplacementNamed('/import'),
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: const Color(0xFF2A2A30),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(I.photo, color: Colors.white),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Take photo',
                    child: GestureDetector(
                      onTap: _shoot,
                      child: Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4),
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 62,
                          height: 62,
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 52),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
