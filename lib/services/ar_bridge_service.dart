import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/services.dart';
import '../models/app_models.dart';

class ArLiveFrame {
  final bool surfaceDetected;
  final double confidence;
  final bool isSnapped;
  final String snapReason;
  final double liveSegmentMeters;
  final double liveAreaSqm;
  final List<MeasurePoint3D> anchors;
  final List<Offset> projectedAnchors; // normalized 0..1 screen coords
  final Offset? projectedCursor; // normalized 0..1 screen coords
  final List<double> segmentLengths;

  const ArLiveFrame({
    required this.surfaceDetected,
    required this.confidence,
    required this.isSnapped,
    required this.snapReason,
    required this.liveSegmentMeters,
    required this.liveAreaSqm,
    required this.anchors,
    this.projectedAnchors = const [],
    this.projectedCursor,
    this.segmentLengths = const [],
  });

  factory ArLiveFrame.fromJson(Map<String, dynamic> json) {
    final anchorsRaw = (json['anchors'] as List<dynamic>? ?? []);
    final anchors = anchorsRaw
        .map((e) => MeasurePoint3D.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    final projRaw = (json['projectedAnchors'] as List<dynamic>? ?? []);
    final projAnchors = projRaw.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return Offset((m['u'] as num).toDouble(), (m['v'] as num).toDouble());
    }).toList();

    Offset? projCursor;
    if (json['projectedCursor'] != null) {
      final m = Map<String, dynamic>.from(json['projectedCursor'] as Map);
      projCursor = Offset((m['u'] as num).toDouble(), (m['v'] as num).toDouble());
    }

    final segs = computeSegments(anchors, closed: false);

    return ArLiveFrame(
      surfaceDetected: json['surfaceDetected'] as bool? ?? false,
      confidence: (json['confidence'] as num? ?? 0.0).toDouble(),
      isSnapped: json['isSnapped'] as bool? ?? false,
      snapReason: json['snapReason'] as String? ?? '',
      liveSegmentMeters: (json['liveSegmentMeters'] as num? ?? 0.0).toDouble(),
      liveAreaSqm: (json['liveAreaSqm'] as num? ?? 0.0).toDouble(),
      anchors: anchors,
      projectedAnchors: projAnchors,
      projectedCursor: projCursor,
      segmentLengths: segs,
    );
  }

  static double computePolygonAreaSqm(List<MeasurePoint3D> pts) {
    if (pts.length < 3) return 0.0;
    double sum = 0.0;
    for (int i = 0; i < pts.length; i++) {
      final p1 = pts[i];
      final p2 = pts[(i + 1) % pts.length];
      sum += (p1.x * p2.z) - (p2.x * p1.z);
    }
    return sum.abs() * 0.5;
  }

  static List<double> computeSegments(List<MeasurePoint3D> pts, {bool closed = false}) {
    if (pts.length < 2) return [];
    final out = <double>[];
    for (int i = 0; i < pts.length - 1; i++) {
      out.add(pts[i].distanceTo(pts[i + 1]));
    }
    if (closed && pts.length >= 3) {
      out.add(pts.last.distanceTo(pts.first));
    }
    return out;
  }
}

/// Bridges Flutter UI to Native Swift (ARKit/RealityKit) and Kotlin (ARCore OpenGL Live Camera).
class ArBridgeService {
  static const MethodChannel _method =
      MethodChannel('com.smartmeasure.pro/ar_engine');
  static const EventChannel _stream =
      EventChannel('com.smartmeasure.pro/ar_live_stream');

  Stream<ArLiveFrame> get liveFrames {
    return _stream.receiveBroadcastStream().map((event) {
      final map = event is String
          ? jsonDecode(event) as Map<String, dynamic>
          : Map<String, dynamic>.from(event as Map);
      return ArLiveFrame.fromJson(map);
    });
  }

  Future<void> addAnchorPoint() async {
    await _method.invokeMethod('addAnchorPoint');
  }

  Future<void> undoLastPoint() async {
    await _method.invokeMethod('undoLastPoint');
  }

  Future<void> clearAllPoints() async {
    await _method.invokeMethod('clearAllPoints');
  }

  Future<void> setMeasureMode(MeasureMode mode) async {
    await _method.invokeMethod('setMeasureMode', {'mode': mode.name});
  }

  Future<void> injectLaserDistance(double meters) async {
    await _method.invokeMethod('injectLaserDistance', {'meters': meters});
  }

  static double computePolygonAreaSqm(List<MeasurePoint3D> pts) =>
      ArLiveFrame.computePolygonAreaSqm(pts);

  static List<double> computeSegments(List<MeasurePoint3D> pts, {bool closed = false}) =>
      ArLiveFrame.computeSegments(pts, closed: closed);

  static bool isNearRightAngle(
    MeasurePoint3D prev,
    MeasurePoint3D anchor,
    MeasurePoint3D cursor, {
    double toleranceDeg = 4.0,
  }) {
    final v1x = prev.x - anchor.x;
    final v1z = prev.z - anchor.z;
    final v2x = cursor.x - anchor.x;
    final v2z = cursor.z - anchor.z;
    final mag1 = math.sqrt(v1x * v1x + v1z * v1z);
    final mag2 = math.sqrt(v2x * v2x + v2z * v2z);
    if (mag1 < 0.05 || mag2 < 0.05) return false;
    final cosTheta = ((v1x * v2x + v1z * v2z) / (mag1 * mag2)).clamp(-1.0, 1.0);
    final angleDeg = math.acos(cosTheta) * 180.0 / math.pi;
    return (angleDeg - 90.0).abs() <= toleranceDeg;
  }
}
