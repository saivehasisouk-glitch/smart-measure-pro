import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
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
  String? _backgroundPhotoPath;

  List<MeasurePoint3D> _anchors = [];
  MeasurePoint3D _simCursor = const MeasurePoint3D(0, 0, 0);
  double _liveSegmentMeters = 0.0;
  double _liveAreaSqm = 0.0;
  double _confidence = 0.92;
  bool _isSnapped = false;
  String _snapReason = '';
  bool _surfaceDetected = true;

  bool get _isMobileArSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    // On Windows 10 / Desktop, default directly to interactive Photo/Canvas measure mode
    _useDesktopCanvas = !_isMobileArSupported;
    if (_isMobileArSupported) {
      _initArStream();
    }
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

  void _initArStream() {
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
      _isSnapped = false;
      _snapReason = '';
      return;
    }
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
        const SnackBar(content: Text('กรุณาวางจุดวัดอย่างน้อย 2 จุดก่อนดำเนินการต่อ')),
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
    final confidenceColor = _confidence >= 0.75
        ? Colors.greenAccent
        : (_confidence >= 0.45 ? Colors.amberAccent : Colors.redAccent);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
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
            _buildInteractiveCanvas(),

          // Center Reticle & Live Rubber-band HUD
          IgnorePointer(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _isSnapped ? Colors.amberAccent : Colors.white,
                        width: 2.2,
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _isSnapped ? Colors.amberAccent : Colors.lightBlueAccent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_anchors.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.lightBlueAccent),
                      ),
                      child: Text(
                        '${_liveSegmentMeters.toStringAsFixed(2)} ม.'
                        '${_liveAreaSqm > 0 ? '  |  ${_liveAreaSqm.toStringAsFixed(2)} ตร.ม.' : ''}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Top Control Bar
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
                        tooltip: 'เลือกรูปหน้างานเพื่อวัดบนภาพ (เหมาะสำหรับ Windows 10)',
                        onPressed: _pickSitePhoto,
                        icon: const Icon(Icons.photo_library_outlined),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: 'รับค่าระยะจากเลเซอร์ Bluetooth',
                        onPressed: () => _bleLaser.emitSimulatedLaserReading(2.45),
                        icon: const Icon(Icons.bluetooth_searching),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.sensors, size: 16, color: confidenceColor),
                            const SizedBox(width: 6),
                            Text(
                              _useDesktopCanvas
                                  ? 'โหมดลากวัดบนหน้าจอ/รูปภาพ (ลากเมาส์หรือนิ้วเพื่อแพน)'
                                  : (_surfaceDetected
                                      ? (_isSnapped
                                          ? _snapReason
                                          : 'ความแม่นยำเซ็นเซอร์ ${(_confidence * 100).toInt()}%')
                                      : 'กรุณาส่ายกล้องช้าๆ เพื่อจับพื้นผิว'),
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (_isMobileArSupported) ...[
                        const SizedBox(width: 8),
                        ActionChip(
                          label: Text(_useDesktopCanvas ? 'โหมดจำลอง' : 'กล้อง AR จริง',
                              style: const TextStyle(fontSize: 11)),
                          onPressed: () => setState(() => _useDesktopCanvas = !_useDesktopCanvas),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Bottom Action Bar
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
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF2563EB),
                      border: Border.all(color: Colors.white, width: 4),
                    ),
                    child: const Icon(Icons.add, color: Colors.white, size: 36),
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

  Widget _buildInteractiveCanvas() {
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
            painter: _CanvasArPainter(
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

class _CanvasArPainter extends CustomPainter {
  final List<MeasurePoint3D> anchors;
  final MeasurePoint3D cursor;
  final bool isAreaMode;
  final bool hasPhoto;

  _CanvasArPainter({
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

    final livePaint = Paint()
      ..color = Colors.amberAccent
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(screenPts.last, center, livePaint);

    for (final p in screenPts) {
      canvas.drawCircle(p, 7, Paint()..color = Colors.white);
      canvas.drawCircle(p, 4.5, Paint()..color = const Color(0xFF2563EB));
    }
  }

  @override
  bool shouldRepaint(covariant _CanvasArPainter oldDelegate) => true;
}
