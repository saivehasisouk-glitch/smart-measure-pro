import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import '../models/app_models.dart';
import '../services/ar_bridge_service.dart';
import '../services/ble_laser_service.dart';
import '../services/database_service.dart';
import 'review_markup_screen.dart';

class ArMeasureScreen extends StatefulWidget {
  final Project project;

  const ArMeasureScreen({super.key, required this.project});

  @override
  State<ArMeasureScreen> createState() => _ArMeasureScreenState();
}

class _ArMeasureScreenState extends State<ArMeasureScreen> {
  final _arBridge = ArBridgeService();
  final _bleLaser = BleLaserService();
  final _picker = ImagePicker();
  StreamSubscription<ArLiveFrame>? _arSub;
  StreamSubscription<double>? _laserSub;

  MeasureMode _mode = MeasureMode.area;
  late bool _useDesktopCanvas;
  bool _cameraPermissionGranted = false;
  bool _checkingPermission = true;
  String? _backgroundPhotoPath;

  // Live AR State
  List<MeasurePoint3D> _anchors = [];
  List<Offset> _projectedAnchors = [];
  Offset _projectedCursor = const Offset(0.5, 0.5);
  List<double> _segmentLengths = [];
  MeasurePoint3D _simCursor = const MeasurePoint3D(0, 0, 0);

  double _liveSegmentMeters = 0.0;
  double _liveAreaSqm = 0.0;
  double _confidence = 0.0;
  bool _isSnapped = false;
  String _snapReason = '';
  bool _surfaceDetected = false;

  bool get _isMobileArSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    _useDesktopCanvas = !_isMobileArSupported;
    _initPermissionsAndAr();

    _laserSub = _bleLaser.distanceStream.listen((meters) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('รับค่าระยะจากเลเซอร์: ${meters.toStringAsFixed(3)} ม.')),
      );
      if (!_useDesktopCanvas) {
        _arBridge.injectLaserDistance(meters);
      } else {
        _addSimulatedPointAtDistance(meters);
      }
    });
  }

  Future<void> _initPermissionsAndAr() async {
    if (!_isMobileArSupported) {
      setState(() {
        _checkingPermission = false;
        _surfaceDetected = true;
        _confidence = 0.95;
      });
      return;
    }

    final status = await Permission.camera.request();
    if (!mounted) return;
    setState(() {
      _cameraPermissionGranted = status.isGranted;
      _checkingPermission = false;
    });

    if (status.isGranted) {
      _initArStream();
    }
  }

  void _initArStream() {
    _arSub?.cancel();
    _arSub = _arBridge.liveFrames.listen(
      (frame) {
        if (!mounted || _useDesktopCanvas) return;
        setState(() {
          _surfaceDetected = frame.surfaceDetected;
          _confidence = frame.confidence;
          _isSnapped = frame.isSnapped;
          _snapReason = frame.snapReason;
          _liveSegmentMeters = frame.liveSegmentMeters;
          _liveAreaSqm = frame.liveAreaSqm;
          _anchors = frame.anchors;
          _projectedAnchors = frame.projectedAnchors;
          _projectedCursor = frame.projectedCursor ?? const Offset(0.5, 0.5);
          _segmentLengths = frame.segmentLengths;
        });
      },
      onError: (_) {
        if (mounted) {
          setState(() => _useDesktopCanvas = true);
        }
      },
    );
  }

  Future<void> _pickSitePhoto() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked != null && mounted) {
      setState(() {
        _backgroundPhotoPath = picked.path;
        _useDesktopCanvas = true;
      });
    }
  }

  void _addSimulatedPointAtDistance(double meters) {
    final base = _anchors.isEmpty ? const MeasurePoint3D(0, 0, 0) : _anchors.last;
    final next = MeasurePoint3D(base.x + meters, 0, base.z);
    setState(() {
      _anchors = [..._anchors, next];
      _simCursor = next;
      _recomputeSimulatedMetrics();
    });
  }

  void _recomputeSimulatedMetrics() {
    if (_anchors.isEmpty) {
      _liveSegmentMeters = 0.0;
      _liveAreaSqm = 0.0;
      _segmentLengths = [];
      _isSnapped = false;
      _snapReason = '';
      return;
    }
    _segmentLengths = ArBridgeService.computeSegments(_anchors, closed: false);
    _liveSegmentMeters = _anchors.last.distanceTo(_simCursor);
    final previewPts = [..._anchors, _simCursor];
    _liveAreaSqm = _mode == MeasureMode.area
        ? ArBridgeService.computePolygonAreaSqm(previewPts)
        : 0.0;

    if (_anchors.length >= 2) {
      final near90 = ArBridgeService.isNearRightAngle(
        _anchors[_anchors.length - 2],
        _anchors.last,
        _simCursor,
      );
      _isSnapped = near90;
      _snapReason = near90 ? 'ล็อกมุมฉาก 90°' : '';
    }
  }

  void _onAddPointPressed() {
    HapticFeedback.mediumImpact();
    if (_useDesktopCanvas) {
      setState(() {
        _anchors = [..._anchors, _simCursor];
        _recomputeSimulatedMetrics();
      });
    } else {
      _arBridge.addAnchorPoint();
    }
  }

  void _onUndoPressed() {
    HapticFeedback.lightImpact();
    if (_useDesktopCanvas) {
      if (_anchors.isNotEmpty) {
        setState(() {
          _anchors = _anchors.sublist(0, _anchors.length - 1);
          _recomputeSimulatedMetrics();
        });
      }
    } else {
      _arBridge.undoLastPoint();
    }
  }

  Future<void> _finishAndReview() async {
    if (_anchors.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณากดปุ่ม + มาร์คจุดวัดอย่างน้อย 2 จุดก่อนครับ')),
      );
      return;
    }
    final isArea = _mode == MeasureMode.area && _anchors.length >= 3;
    final segments = ArBridgeService.computeSegments(_anchors, closed: isArea);
    final area = isArea ? ArBridgeService.computePolygonAreaSqm(_anchors) : 0.0;

    final record = MeasurementRecord(
      id: const Uuid().v4(),
      projectId: widget.project.id,
      roomName: 'พื้นที่ที่วัด #1',
      mode: _mode,
      points: _anchors,
      segmentLengthsMeters: segments,
      grossAreaSqm: area,
      photoPath: _backgroundPhotoPath,
      createdAt: DateTime.now(),
    );

    await DatabaseService.instance.upsertMeasurement(record);
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewMarkupScreen(
          project: widget.project,
          measurement: record,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _arSub?.cancel();
    _laserSub?.cancel();
    _bleLaser.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingPermission) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    if (_isMobileArSupported && !_cameraPermissionGranted && !_useDesktopCanvas) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.videocam_off, color: Colors.white70, size: 64),
                const SizedBox(height: 16),
                const Text(
                  'ต้องอนุญาตสิทธิ์กล้องเพื่อเปิดวิดีโอ AR วัดระยะ',
                  style: TextStyle(color: Colors.white, fontSize: 16),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _initPermissionsAndAr,
                  child: const Text('อนุญาตการใช้กล้อง'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final confidenceColor = _confidence >= 0.75
        ? Colors.greenAccent
        : (_confidence >= 0.45 ? Colors.amberAccent : Colors.redAccent);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. REAL LIVE CAMERA VIDEO FEED (iOS RealityKit / Android ARCore OpenGL)
          if (!_useDesktopCanvas && Platform.isIOS)
            const UiKitView(
              viewType: 'com.smartmeasure.pro/ar_view',
              creationParamsCodec: StandardMessageCodec(),
            )
          else if (!_useDesktopCanvas && Platform.isAndroid)
            const AndroidView(
              viewType: 'com.smartmeasure.pro/ar_view',
              creationParamsCodec: StandardMessageCodec(),
            )
          else
            _buildDesktopPhotoCanvas(),

          // 2. LIVE 3D-PROJECTED RUBBER-BAND LINES & FLOATING METER LABELS OVER REAL VIDEO
          if (!_useDesktopCanvas)
            IgnorePointer(
              child: CustomPaint(
                painter: _LiveArOverlayPainter(
                  projectedAnchors: _projectedAnchors,
                  projectedCursor: _projectedCursor,
                  segmentLengths: _segmentLengths,
                  liveSegmentMeters: _liveSegmentMeters,
                  isAreaMode: _mode == MeasureMode.area,
                  surfaceDetected: _surfaceDetected,
                ),
              ),
            ),

          // 3. Center Reticle (Target Crosshair)
          IgnorePointer(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _surfaceDetected
                            ? (_isSnapped ? Colors.amberAccent : Colors.white)
                            : Colors.white38,
                        width: 2.4,
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _surfaceDetected
                              ? Colors.amberAccent
                              : Colors.white38,
                        ),
                      ),
                    ),
                  ),
                  if (_anchors.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.amberAccent, width: 1.5),
                      ),
                      child: Text(
                        '${_liveSegmentMeters.toStringAsFixed(2)} ม.'
                        '${_liveAreaSqm > 0 ? '  •  พื้นที่ ${_liveAreaSqm.toStringAsFixed(2)} ตร.ม.' : ''}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // 4. Top Control Bar
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton.filledTonal(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                      const Spacer(),
                      SegmentedButton<MeasureMode>(
                        segments: const [
                          ButtonSegment(value: MeasureMode.line, label: Text('เส้นตรง')),
                          ButtonSegment(value: MeasureMode.area, label: Text('พื้นที่')),
                        ],
                        selected: {_mode},
                        onSelectionChanged: (set) {
                          setState(() => _mode = set.first);
                          if (!_useDesktopCanvas) _arBridge.setMeasureMode(_mode);
                        },
                      ),
                      const Spacer(),
                      IconButton.filledTonal(
                        tooltip: 'เลือกรูปหน้างานเพื่อวัดบนภาพ',
                        onPressed: _pickSitePhoto,
                        icon: const Icon(Icons.photo_library_outlined),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sensors, size: 16, color: confidenceColor),
                        const SizedBox(width: 6),
                        Text(
                          _useDesktopCanvas
                              ? 'โหมดวัดบนรูป/คอมพิวเตอร์ (กด + มาร์คจุดแล้วลากเมาส์)'
                              : (_surfaceDetected
                                  ? (_anchors.isEmpty
                                      ? 'จับพื้นผิวได้แล้ว! กดปุ่ม + มาร์คจุดแรกแล้วแพนกล้อง'
                                      : 'แพนกล้องเพื่อดูระยะสด • กด + มาร์คจุดถัดไป')
                                  : 'ส่ายกล้องช้าๆ ไปที่พื้นหรือวัตถุเพื่อให้ AR จับระยะ...'),
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 5. Bottom Action Bar
          Positioned(
            left: 16,
            right: 16,
            bottom: 32,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  onPressed: _onUndoPressed,
                  icon: const Icon(Icons.undo, color: Colors.white),
                ),
                GestureDetector(
                  onTap: _onAddPointPressed,
                  child: Container(
                    width: 74,
                    height: 74,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF2563EB),
                      border: Border.all(color: Colors.white, width: 4),
                    ),
                    child: const Icon(Icons.add, color: Colors.white, size: 38),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _finishAndReview,
                  icon: const Icon(Icons.check),
                  label: const Text('เสร็จสิ้น'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopPhotoCanvas() {
    return GestureDetector(
      onPanUpdate: (details) {
        setState(() {
          _simCursor = MeasurePoint3D(
            _simCursor.x + details.delta.dx / 100.0,
            0,
            _simCursor.z + details.delta.dy / 100.0,
          );
          _recomputeSimulatedMetrics();
        });
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_backgroundPhotoPath != null)
            Image.file(File(_backgroundPhotoPath!), fit: BoxFit.contain),
          CustomPaint(
            painter: _DesktopCanvasPainter(
              anchors: _anchors,
              cursor: _simCursor,
              isAreaMode: _mode == MeasureMode.area,
              hasPhoto: _backgroundPhotoPath != null,
            ),
            child: Container(color: Colors.transparent),
          ),
        ],
      ),
    );
  }
}

/// Paints crisp 3D-projected lines, anchor pins, shaded area, and floating meter labels over LIVE camera video.
class _LiveArOverlayPainter extends CustomPainter {
  final List<Offset> projectedAnchors;
  final Offset projectedCursor;
  final List<double> segmentLengths;
  final double liveSegmentMeters;
  final bool isAreaMode;
  final bool surfaceDetected;

  _LiveArOverlayPainter({
    required this.projectedAnchors,
    required this.projectedCursor,
    required this.segmentLengths,
    required this.liveSegmentMeters,
    required this.isAreaMode,
    required this.surfaceDetected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (projectedAnchors.isEmpty) return;

    Offset toPx(Offset norm) => Offset(norm.dx * size.width, norm.dy * size.height);
    final pts = projectedAnchors.map(toPx).toList();
    final curPx = toPx(projectedCursor);

    // 1. Live translucent area polygon over the real video
    if (isAreaMode && pts.length >= 2 && surfaceDetected) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      path.lineTo(curPx.dx, curPx.dy);
      path.close();
      canvas.drawPath(
        path,
        Paint()..color = const Color(0xFF38BDF8).withOpacity(0.22),
      );
    }

    // 2. Confirmed segments + floating length pills
    final confirmedPaint = Paint()
      ..color = const Color(0xFF38BDF8)
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < pts.length - 1; i++) {
      canvas.drawLine(pts[i], pts[i + 1], confirmedPaint);
      if (i < segmentLengths.length) {
        final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
        _drawLabelPill(canvas, mid, '${segmentLengths[i].toStringAsFixed(2)} ม.', Colors.white, Colors.black87);
      }
    }

    // 3. Live Rubber-band line following camera pan + real-time meter pill
    if (surfaceDetected) {
      final livePaint = Paint()
        ..color = Colors.amberAccent
        ..strokeWidth = 4.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(pts.last, curPx, livePaint);

      final midLive = Offset((pts.last.dx + curPx.dx) / 2, (pts.last.dy + curPx.dy) / 2);
      _drawLabelPill(canvas, midLive, '${liveSegmentMeters.toStringAsFixed(2)} ม.', Colors.amberAccent, Colors.black);
    }

    // 4. Anchor pins locked to physical points in video
    for (final p in pts) {
      canvas.drawCircle(p, 9, Paint()..color = Colors.white);
      canvas.drawCircle(p, 5.5, Paint()..color = const Color(0xFF2563EB));
    }
  }

  void _drawLabelPill(Canvas canvas, Offset center, String text, Color bg, Color fg) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = Rect.fromCenter(
      center: center,
      width: tp.width + 16,
      height: tp.height + 8,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      Paint()..color = bg,
    );
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _LiveArOverlayPainter oldDelegate) => true;
}

class _DesktopCanvasPainter extends CustomPainter {
  final List<MeasurePoint3D> anchors;
  final MeasurePoint3D cursor;
  final bool isAreaMode;
  final bool hasPhoto;

  _DesktopCanvasPainter({
    required this.anchors,
    required this.cursor,
    required this.isAreaMode,
    required this.hasPhoto,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (!hasPhoto) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0F172A));
      final gridPaint = Paint()
        ..color = Colors.white10
        ..strokeWidth = 1;
      for (double x = 0; x < size.width; x += 40) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      }
      for (double y = 0; y < size.height; y += 40) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
    }

    final center = Offset(size.width / 2, size.height / 2);
    Offset toScreen(MeasurePoint3D p) => Offset(
          center.dx + (p.x - cursor.x) * 100.0,
          center.dy + (p.z - cursor.z) * 100.0,
        );

    final screenPts = anchors.map(toScreen).toList();
    if (screenPts.isEmpty) return;

    if (isAreaMode && screenPts.length >= 2) {
      final path = Path()..moveTo(screenPts.first.dx, screenPts.first.dy);
      for (final p in screenPts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      path.lineTo(center.dx, center.dy);
      path.close();
      canvas.drawPath(
        path,
        Paint()..color = const Color(0xFF38BDF8).withOpacity(0.24),
      );
    }

    final linePaint = Paint()
      ..color = const Color(0xFF38BDF8)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < screenPts.length - 1; i++) {
      canvas.drawLine(screenPts[i], screenPts[i + 1], linePaint);
    }

    canvas.drawLine(
      screenPts.last,
      center,
      Paint()
        ..color = Colors.amberAccent
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );

    for (final p in screenPts) {
      canvas.drawCircle(p, 7, Paint()..color = Colors.white);
      canvas.drawCircle(p, 4.5, Paint()..color = const Color(0xFF2563EB));
    }
  }

  @override
  bool shouldRepaint(covariant _DesktopCanvasPainter oldDelegate) => true;
}
