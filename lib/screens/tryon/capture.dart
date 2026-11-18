part of '../tryon.dart';

// The try-on photo, hands-free. Prop the phone up and step back: the camera follows you live,
// with the chosen clothes drawn on you, and says what to change ("Step back until your feet are
// in the picture"). When the pose is right and you hold still, it counts down and takes the photo
// by itself. Where the camera cannot be followed live, it counts down, takes a photo, checks it,
// and tries again until the pose is right.

/// A camera frame, upright and small, made in a background isolate. (Top-level, so the isolate is
/// sent only the frame — a closure inside the screen would try to send the whole screen.)
Future<RGBImage> _uprightFrame(CameraFrame frame, int rotation) => Isolate.run(() => frameToRgb(frame, rotation, 320));

class BodyCaptureScreen extends StatefulWidget {
  /// The clothes to show on the person while they get into position.
  final List<TryPiece> pieces;
  const BodyCaptureScreen({super.key, this.pieces = const []});
  @override
  State<BodyCaptureScreen> createState() => _BodyCaptureScreenState();
}

enum _Step { ready, live, counting, checking, retry }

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

  // live following
  bool _streaming = false; // a phone's frame stream is on
  bool _webLoop = false; // the browser's picture loop should run
  Future<void>? _loopDone; // finishes when it has stopped (no picture is being taken)
  bool _busy = false; // a frame is being read
  int _frameFailures = 0;
  bool _initing = false; // the camera is being opened
  int _framesRead = 0;
  Timer? _watchdog;
  bool _liveFailed = false; // following live did not work here: count down and check instead
  List<PreparedPiece> _pieces = const [];
  List<(PreparedPiece, FitMesh)> _fits = const [];
  int _version = 0;
  Size? _frame; // the frame size the fits are in
  (double, double, double)? _track; // where the person was in the last frame
  final _smooth = JointSmoother();
  DateTime? _steadySince;
  DateTime? _holdUntil; // after "Wait": no countdown before this
  List<int> _rotations = const [0];
  int _rotation = 0, _misses = 0;
  bool _rotationFound = false;

  static const firstCount = 5, retryCount = 4, liveCount = 3;
  static const steady = Duration(milliseconds: 800);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
    // have the pose model ready by the time the first photo is taken
    unawaited(PoseEngine.instance.warmUp().catchError((Object _) {}));
    unawaited(_loadPieces());
  }

  Future<void> _loadPieces() async {
    final store = context.storeRead;
    final out = <PreparedPiece>[];
    for (final p in widget.pieces) {
      try {
        final r = await preparePiece(p, store.blob);
        if (r != null && r.notStraight == null) {
          out.add(r);
        } else {
          r?.dispose();
        }
      } catch (e) {
        debugPrint('Could not prepare ${p.name} for the live preview: $e');
      }
    }
    if (!mounted) {
      for (final p in out) {
        p.dispose();
      }
      return;
    }
    setState(() => _pieces = out);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = cam;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _timer?.cancel();
      if (c != null) {
        setState(() {
          cam = null;
          _fits = const [];
          if (step != _Step.ready) step = _liveFailed ? _Step.ready : _Step.live;
        });
        _stopFollowing(c).whenComplete(c.dispose);
      }
    } else if (state == AppLifecycleState.resumed && cam == null && camOk != false) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    // the permission prompt sends the app to the background and back while the camera opens:
    // never open it twice
    if (_initing) return;
    _initing = true;
    try {
      if (cams.isEmpty) {
        cams = await availableCameras();
        if (cams.isEmpty) throw Exception('no camera');
        // the front camera, so the guide can be seen from where you stand
        final front = cams.indexWhere((c) => c.lensDirection == CameraLensDirection.front);
        camIndex = front >= 0 ? front : 0;
      }
      final c = CameraController(
        cams[camIndex],
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: kIsWeb ? null : (defaultTargetPlatform == TargetPlatform.iOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420),
      );
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        cam = c;
        camOk = true;
      });
      _startFollowing();
    } catch (_) {
      if (mounted) setState(() => camOk = false);
    } finally {
      _initing = false;
    }
  }

  bool get _front => cams.isNotEmpty && cams[camIndex].lensDirection == CameraLensDirection.front;

  // ------------------------------------------------------------------ following live
  void _startFollowing() {
    final c = cam;
    if (c == null || _liveFailed || _gone) return;
    _track = null;
    _smooth.reset();
    _steadySince = null;
    _misses = 0;
    if (step == _Step.ready || step == _Step.retry) step = _Step.live;
    // no frame read at all in a while (a camera that does not deliver them): count down instead
    final readBefore = _framesRead;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 8), () {
      if (!mounted || _gone || _framesRead > readBefore || (step != _Step.live && step != _Step.counting)) return;
      debugPrint('No live frames: using the countdown camera');
      _stopFollowing();
      setState(() {
        _liveFailed = true;
        step = _Step.ready;
        _fits = const [];
      });
    });
    if (kIsWeb) {
      // the browser has no frame stream: grab the picture a few times a second
      if (!_webLoop) _loopDone = _runWebLoop();
      return;
    }
    if (_streaming) return;
    if (!c.supportsImageStreaming()) {
      setState(() {
        _liveFailed = true;
        step = _Step.ready;
      });
      return;
    }
    try {
      c.startImageStream(_onImage);
      _streaming = true;
    } catch (e) {
      debugPrint('Live preview unavailable: $e');
      setState(() {
        _liveFailed = true;
        step = _Step.ready;
      });
    }
  }

  /// [controller]: the camera to stop (when it has already been let go of as [cam]).
  Future<void> _stopFollowing([CameraController? controller]) async {
    _webLoop = false;
    final c = controller ?? cam;
    final streaming = _streaming;
    _streaming = false;
    // a picture taken for the preview must finish before the real one is taken
    await _loopDone?.catchError((Object _) {});
    _loopDone = null;
    if (streaming && c != null) {
      try {
        await c.stopImageStream();
      } catch (_) {}
    }
  }

  Future<void> _runWebLoop() async {
    _webLoop = true;
    var failures = 0;
    while (_webLoop && mounted && !_gone) {
      final c = cam;
      if (c == null || !c.value.isInitialized) break;
      if (step != _Step.live && step != _Step.counting) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        continue;
      }
      try {
        final shot = await c.takePicture();
        final img = await decodeForEngine(await shot.readAsBytes(), 320);
        await _read(img);
        failures = 0;
      } catch (e) {
        debugPrint('Live frame failed: $e');
        if (++failures > 5) {
          _webLoop = false;
          if (mounted) {
            setState(() {
              _liveFailed = true;
              step = _Step.ready;
            });
          }
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    _webLoop = false;
  }

  void _onImage(CameraImage image) {
    if (_busy || !mounted || _gone || (step != _Step.live && step != _Step.counting)) return;
    _busy = true;
    if (_rotations.length == 1 && _rotations.first == 0) {
      final portrait = MediaQuery.of(context).orientation == Orientation.portrait;
      _rotations = rotationGuesses(cams[camIndex].sensorOrientation, frameIsLandscape: image.width > image.height, screenIsPortrait: portrait);
    }
    final frame = CameraFrame(
      image.width,
      image.height,
      image.format.group == ImageFormatGroup.bgra8888 ? 'bgra8888' : 'yuv420',
      [for (final p in image.planes) Uint8List.fromList(p.bytes)],
      [for (final p in image.planes) p.bytesPerRow],
      [for (final p in image.planes) p.bytesPerPixel ?? 1],
    );
    final rot = _rotations[_rotation % _rotations.length];
    _uprightFrame(frame, rot)
        .then(_read)
        .then(
          (_) => _frameFailures = 0,
          onError: (Object e) {
            debugPrint('Live frame failed: $e');
            // frames that keep failing: count down and check the photo instead
            if (++_frameFailures > 10 && mounted) {
              _stopFollowing();
              setState(() {
                _liveFailed = true;
                step = _Step.ready;
              });
            }
          },
        )
        .whenComplete(() => _busy = false);
  }

  /// One frame: find the person, fit the clothes, and see if the pose is right.
  Future<void> _read(RGBImage img) async {
    final pose = await poseTracker(img, _track);
    _framesRead++;
    if (!mounted || _gone) return;
    final found = pose != null && pose.score >= 0.5;
    if (!found) {
      _track = null;
      _smooth.reset();
      // a phone that turns its frames another way than it says: try the next way
      if (!kIsWeb && !_rotationFound && ++_misses >= 8 && _rotations.length > 1) {
        _misses = 0;
        _rotation++;
      }
      setState(() {
        _fits = const [];
        _version++;
        problem = 'Step into the outline, facing the phone';
        _steadySince = null;
        if (step == _Step.counting) _cancelCount();
      });
      return;
    }
    _misses = 0;
    _rotationFound = true; // this way round is right: keep it
    _track = pose.next;
    final fw = img.w.toDouble(), fh = img.h.toDouble();
    final joints = jointsFromList(_smooth.add(jointsToList(pose.joints), jump: 0.12 * math.max(fw, fh)));
    final smoothed = BodyPose(joints, pose.seen, pose.score, img.w, img.h);
    final p = tryOnPoseProblem(smoothed);
    List<(PreparedPiece, FitMesh)> fits = const [];
    if (_pieces.isNotEmpty) {
      try {
        fits = fitAll(_pieces, joints);
      } catch (e) {
        debugPrint('Live fit failed: $e');
      }
    }
    final now = DateTime.now();
    setState(() {
      _fits = fits;
      _frame = Size(fw, fh);
      _version++;
      problem = p;
      if (p != null) {
        _steadySince = null;
        if (step == _Step.counting) _cancelCount();
      } else {
        final held = _holdUntil != null && now.isBefore(_holdUntil!);
        if (held) {
          _steadySince = null;
        } else {
          _steadySince ??= now;
          if (step == _Step.live && now.difference(_steadySince!) >= steady) _countDown(liveCount);
        }
      }
    });
  }

  void _cancelCount() {
    _timer?.cancel();
    step = _Step.live;
    // a fresh steady spell is needed before it counts again
    _steadySince = null;
  }

  /// "Wait": no countdown for a few seconds, however still the person stands.
  void _wait() {
    setState(_cancelCount);
    _holdUntil = DateTime.now().add(const Duration(seconds: 4));
  }

  // ------------------------------------------------------------------ counting down, taking it
  Future<void> _flip() async {
    if (cams.length < 2 || _initing) return;
    _stop();
    await _stopFollowing();
    final old = cam;
    setState(() {
      cam = null;
      _fits = const [];
    });
    await old?.dispose();
    camIndex = (camIndex + 1) % cams.length;
    _rotations = const [0];
    _rotation = 0;
    _rotationFound = false;
    await _initCamera();
  }

  void _stop() {
    _timer?.cancel();
    if (mounted) {
      final followAgain = !_liveFailed && cam != null;
      setState(() {
        step = followAgain ? _Step.live : _Step.ready;
        problem = null;
        _steadySince = null;
      });
      // (a photo being checked stopped the live view: start it again)
      if (followAgain) _startFollowing();
    }
  }

  void _countDown(int from) {
    _timer?.cancel();
    step = _Step.counting;
    count = from;
    if (mounted) setState(() {});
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
      await _stopFollowing();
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
        if (!mounted || step != _Step.retry) return;
        if (_liveFailed) {
          _countDown(retryCount);
        } else {
          setState(() => step = _Step.live);
          _startFollowing();
        }
      });
    } catch (e) {
      debugPrint('Try-on photo failed: $e');
      if (mounted) {
        _stop();
        if (!_liveFailed) _startFollowing();
        context.toast('Could not take the photo');
      }
    }
  }

  @override
  void dispose() {
    _gone = true;
    _webLoop = false;
    _timer?.cancel();
    _watchdog?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    final c = cam;
    if (_streaming && c != null) {
      c.stopImageStream().catchError((_) {}).whenComplete(c.dispose);
    } else {
      c?.dispose();
    }
    for (final p in _pieces) {
      p.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    final c = cam;
    final live = c != null && c.value.isInitialized;
    final following = !_liveFailed && live;
    final running = step != _Step.ready;
    // phones report the sensor's size (landscape) for a portrait preview; browsers report it as shown
    final viewW = ((kIsWeb ? c?.value.previewSize?.width : c?.value.previewSize?.height) ?? 1080).toDouble();
    final viewH = ((kIsWeb ? c?.value.previewSize?.height : c?.value.previewSize?.width) ?? 1920).toDouble();
    final dressing = _fits.isNotEmpty;
    final String line = switch (step) {
      _Step.ready =>
        camOk == false
            ? 'The camera is not available here'
            : 'Prop the phone up, step back until all of you fits the outline, arms a little away from your sides',
      _Step.live => problem ?? (dressing ? 'Hold still…' : 'Looking for you…'),
      _Step.counting => 'Hold still',
      _Step.checking => 'Checking your pose…',
      _Step.retry => problem ?? 'Trying again',
    };
    final warn = step == _Step.retry || (step == _Step.live && problem != null && _frame != null);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: live
                ? FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(width: viewW, height: viewH, child: CameraPreview(c)),
                  )
                : const SizedBox(),
          ),
          // the chosen clothes, on the person
          if (dressing && _frame != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: LiveOverlayPainter(
                    _fits,
                    frameW: _frame!.width,
                    frameH: _frame!.height,
                    viewW: viewW,
                    viewH: viewH,
                    // Android's front-camera preview is a mirror image but its frames are not;
                    // the browser and iPhone mirror both
                    mirror: !kIsWeb && _front && defaultTargetPlatform == TargetPlatform.android,
                    version: _version,
                  ),
                ),
              ),
            ),
          // the outline to stand in (faint once the clothes follow the person)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: dressing ? 0.25 : 1,
                duration: const Duration(milliseconds: 300),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(0, pad.top + 76, 0, pad.bottom + 150),
                  child: CustomPaint(
                    painter: _GuidePainter(
                      warn
                          ? const Color(0xFFFFC46B)
                          : (step == _Step.counting || (step == _Step.live && problem == null && _frame != null) ? const Color(0xFF7CE0A3) : Colors.white),
                    ),
                  ),
                ),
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
                        color: warn ? const Color(0xFFFFC46B) : Colors.white,
                        fontSize: running && step != _Step.ready ? 18 : 15,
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
                  else if (following && (step == _Step.live || step == _Step.counting))
                    Btn(
                      step == _Step.counting ? 'Wait' : 'Take it now',
                      block: true,
                      kind: BtnKind.ghost,
                      onTap: step == _Step.counting ? _wait : _shoot,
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
    final pts = [
      // left side, from the neck down the arm and back up to the armpit
      (-0.035, 0.155), (-0.12, 0.185), (-0.185, 0.47), (-0.145, 0.475), (-0.085, 0.26),
      // down the side, the leg, across the foot, up the inside leg
      (-0.085, 0.5), (-0.09, 0.97), (-0.03, 0.97), (0.0, 0.56),
      // and the right side, mirrored
      (0.03, 0.97), (0.09, 0.97), (0.085, 0.5), (0.085, 0.26), (0.145, 0.475), (0.185, 0.47), (0.12, 0.185), (0.035, 0.155),
    ];
    final body = Path()..moveTo(p(pts[0].$1, pts[0].$2).dx, p(pts[0].$1, pts[0].$2).dy);
    for (final (x, y) in pts.skip(1)) {
      final q = p(x, y);
      body.lineTo(q.dx, q.dy);
    }
    final head = Rect.fromCenter(center: p(0, 0.085), width: 0.11 * k, height: 0.14 * k);
    for (final paint in [shade, line]) {
      canvas.drawPath(body, paint);
      canvas.drawOval(head, paint);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.color != color;
}
