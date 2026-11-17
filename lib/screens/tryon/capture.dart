part of '../tryon.dart';

// The try-on photo, hands-free: prop the phone up, step back into the outline; it counts down,
// takes a photo, checks the pose, and tries again by itself until the pose is right.

class BodyCaptureScreen extends StatefulWidget {
  const BodyCaptureScreen({super.key});
  @override
  State<BodyCaptureScreen> createState() => _BodyCaptureScreenState();
}

enum _Step { ready, counting, checking, retry }

class _BodyCaptureScreenState extends State<BodyCaptureScreen> with WidgetsBindingObserver {
  CameraController? cam;
  List<CameraDescription> cams = const [];
  int camIndex = 0;
  bool? camOk;
  _Step step = _Step.ready;
  int count = 0;
  String? problem;
  Timer? _timer;
  bool _gone = false;

  static const firstCount = 5, retryCount = 4;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
    // have the pose model ready by the time the first photo is taken
    unawaited(PoseEngine.instance.warmUp().catchError((Object _) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = cam;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stop();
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
      if (cams.isEmpty) {
        cams = await availableCameras();
        if (cams.isEmpty) throw Exception('no camera');
        // the front camera, so the guide can be seen from where you stand
        final front = cams.indexWhere((c) => c.lensDirection == CameraLensDirection.front);
        camIndex = front >= 0 ? front : 0;
      }
      final c = CameraController(cams[camIndex], ResolutionPreset.high, enableAudio: false);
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

  Future<void> _flip() async {
    if (cams.length < 2) return;
    _stop();
    final old = cam;
    setState(() => cam = null);
    await old?.dispose();
    camIndex = (camIndex + 1) % cams.length;
    await _initCamera();
  }

  void _stop() {
    _timer?.cancel();
    if (mounted) {
      setState(() {
        step = _Step.ready;
        problem = null;
      });
    }
  }

  void _countDown(int from) {
    _timer?.cancel();
    setState(() {
      step = _Step.counting;
      count = from;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (count > 1) {
        Haptics.tap();
        setState(() => count--);
      } else {
        t.cancel();
        _shoot();
      }
    });
  }

  Future<void> _shoot() async {
    final c = cam;
    if (c == null || !c.value.isInitialized) return _stop();
    setState(() => step = _Step.checking);
    final store = context.storeRead;
    try {
      final shot = await c.takePicture();
      final r = await readBody(await shot.readAsBytes());
      if (!mounted || _gone || step != _Step.checking) return;
      if (r.problem == null) {
        await keepBody(store, r);
        Haptics.success();
        if (mounted && !_gone) {
          _gone = true;
          Navigator.of(context).pop(true);
        }
        return;
      }
      // not right yet: say what to change and go again
      setState(() {
        step = _Step.retry;
        problem = r.problem;
      });
      _timer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted && step == _Step.retry) _countDown(retryCount);
      });
    } catch (e) {
      debugPrint('Try-on photo failed: $e');
      if (mounted) {
        _stop();
        context.toast('Could not take the photo');
      }
    }
  }

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    cam?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    final c = cam;
    final live = c != null && c.value.isInitialized;
    final running = step != _Step.ready;
    final String line = switch (step) {
      _Step.ready =>
        camOk == false
            ? 'The camera is not available here'
            : 'Prop the phone up, step back until all of you fits the outline, arms a little away from your sides',
      _Step.counting => problem ?? 'Hold still',
      _Step.checking => 'Checking your pose…',
      _Step.retry => problem ?? 'Trying again',
    };
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: live
                ? FittedBox(
                    fit: BoxFit.cover,
                    // phones report the sensor's size (landscape) for a portrait preview; browsers report it as shown
                    child: SizedBox(
                      width: (kIsWeb ? c.value.previewSize?.width : c.value.previewSize?.height) ?? 1080,
                      height: (kIsWeb ? c.value.previewSize?.height : c.value.previewSize?.width) ?? 1920,
                      child: CameraPreview(c),
                    ),
                  )
                : const SizedBox(),
          ),
          // the outline to stand in
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: EdgeInsets.fromLTRB(0, pad.top + 76, 0, pad.bottom + 150),
                child: CustomPaint(painter: _GuidePainter(step == _Step.retry ? const Color(0xFFFFC46B) : Colors.white)),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            top: pad.top + 16,
            child: Row(
              children: [
                IconBtn(I.close, label: 'Close camera', bg: const Color(0x73000000), fg: Colors.white, onTap: () => Navigator.pop(context, false)),
                const Spacer(),
                if (cams.length > 1) IconBtn(Icons.cameraswitch_outlined, label: 'Switch camera', bg: const Color(0x73000000), fg: Colors.white, onTap: _flip),
              ],
            ),
          ),
          if (step == _Step.counting)
            Center(
              child: Text(
                '$count',
                style: const TextStyle(
                  fontFamily: T.display,
                  fontSize: 140,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  shadows: [Shadow(color: Color(0xAA000000), blurRadius: 18)],
                ),
              ),
            ),
          if (step == _Step.checking) const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(22, 16, 22, pad.bottom + 20),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)], stops: [0, 0.35]),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      line,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: step == _Step.retry ? const Color(0xFFFFC46B) : Colors.white,
                        fontSize: step == _Step.retry || problem != null && running ? 18 : 15,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        shadows: const [Shadow(color: Color(0x99000000), blurRadius: 6)],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (camOk == false)
                    Btn(
                      'Choose a photo instead',
                      block: true,
                      kind: BtnKind.ghost,
                      onTap: () async {
                        final nav = Navigator.of(context);
                        final ok = await chooseBodyPhoto(context);
                        if (ok) nav.pop(true);
                      },
                    )
                  else if (running)
                    Btn('Stop', block: true, kind: BtnKind.ghost, onTap: _stop)
                  else
                    Btn('Start — photo in $firstCount seconds', block: true, kind: BtnKind.accent, onTap: live ? () => _countDown(firstCount) : null),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A standing figure to line up with: head, shoulders, arms a little out, legs slightly apart.
class _GuidePainter extends CustomPainter {
  final Color color;
  _GuidePainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    // the figure is 0.42 wide for 1.0 tall, centred
    final h = size.height, w = h * 0.42 > size.width * 0.9 ? size.width * 0.9 : h * 0.42;
    final ox = (size.width - w) / 2, k = w / 0.42;
    Offset p(double x, double y) => Offset(ox + (x + 0.21) * k, y * k);
    final line = Paint()
      ..color = color.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final shade = Paint()
      ..color = const Color(0x55000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final body = Path()
      // left side, from the neck down the arm and back up to the armpit
      ..moveTo(p(-0.035, 0.155).dx, p(-0.035, 0.155).dy)
      ..lineTo(p(-0.12, 0.185).dx, p(-0.12, 0.185).dy)
      ..lineTo(p(-0.185, 0.47).dx, p(-0.185, 0.47).dy)
      ..lineTo(p(-0.145, 0.475).dx, p(-0.145, 0.475).dy)
      ..lineTo(p(-0.085, 0.26).dx, p(-0.085, 0.26).dy)
      // down the side, the leg, across the foot, up the inside leg
      ..lineTo(p(-0.085, 0.5).dx, p(-0.085, 0.5).dy)
      ..lineTo(p(-0.09, 0.97).dx, p(-0.09, 0.97).dy)
      ..lineTo(p(-0.03, 0.97).dx, p(-0.03, 0.97).dy)
      ..lineTo(p(0, 0.56).dx, p(0, 0.56).dy)
      // and the right side, mirrored
      ..lineTo(p(0.03, 0.97).dx, p(0.03, 0.97).dy)
      ..lineTo(p(0.09, 0.97).dx, p(0.09, 0.97).dy)
      ..lineTo(p(0.085, 0.5).dx, p(0.085, 0.5).dy)
      ..lineTo(p(0.085, 0.26).dx, p(0.085, 0.26).dy)
      ..lineTo(p(0.145, 0.475).dx, p(0.145, 0.475).dy)
      ..lineTo(p(0.185, 0.47).dx, p(0.185, 0.47).dy)
      ..lineTo(p(0.12, 0.185).dx, p(0.12, 0.185).dy)
      ..lineTo(p(0.035, 0.155).dx, p(0.035, 0.155).dy);
    final head = Rect.fromCenter(center: p(0, 0.085), width: 0.11 * k, height: 0.14 * k);
    for (final paint in [shade, line]) {
      canvas.drawPath(body, paint);
      canvas.drawOval(head, paint);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.color != color;
}
