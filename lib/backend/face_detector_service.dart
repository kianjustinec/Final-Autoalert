import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show WriteBuffer;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

class BlinkMetrics {
  const BlinkMetrics({
    required this.ear,
    required this.mar,
    required this.isDrowsy,
    required this.alertReasons,
  });

  final double ear;
  final double mar;
  final bool isDrowsy;
  final List<String> alertReasons;
}

class FaceDetectorService {
  FaceDetectorService({FaceDetector? detector})
      : _detector = detector ?? FaceDetector(options: FaceDetectorOptions(
          enableContours: true,
          enableClassification: true,
          enableLandmarks: true,
        ));

  final FaceDetector _detector;

  final _metricsController = StreamController<BlinkMetrics>.broadcast();
  Stream<BlinkMetrics> get metricsStream => _metricsController.stream;

  CameraController? _cameraController;
  DateTime? _lastProcessed;
  final Duration _processingInterval = const Duration(milliseconds: 150);
  bool _isProcessing = false;

  Future<void> initialize(CameraDescription camera) async {
    _cameraController = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    await _cameraController!.initialize();
    _cameraController!.startImageStream(_handleCameraImage);
  }

  Future<void> dispose() async {
    await _cameraController?.stopImageStream();
    await _cameraController?.dispose();
    await _detector.close();
    await _metricsController.close();
  }

  Future<void> _handleCameraImage(CameraImage image) async {
    if (_metricsController.isClosed) return;
    final controller = _cameraController;
    if (controller == null || !controller.value.isStreamingImages) return;

    final now = DateTime.now();
    if (_lastProcessed != null && now.difference(_lastProcessed!) < _processingInterval) {
      return;
    }
    if (_isProcessing) return;
    _isProcessing = true;
    _lastProcessed = now;

    final inputImage = _convertToInputImage(image, controller);
    if (inputImage == null) {
      _isProcessing = false;
      return;
    }
    final faces = await _detector.processImage(inputImage);
    _isProcessing = false;
    if (faces.isEmpty) return;
    final face = faces.first;
    final leftEye = _extractContour(face, FaceContourType.leftEye);
    final rightEye = _extractContour(face, FaceContourType.rightEye);
    final upperLip = _extractContour(face, FaceContourType.upperLipBottom);
    final lowerLip = _extractContour(face, FaceContourType.lowerLipTop);
    if (leftEye.length < 6 || rightEye.length < 6 || upperLip.isEmpty || lowerLip.isEmpty) return;

    final ear = _eyeAspectRatio(leftEye.take(6).toList(), rightEye.take(6).toList());
    final mar = _mouthAspectRatio(upperLip, lowerLip);
    final reasons = <String>[];
    var isDrowsy = false;
    const earThreshold = 0.18;
    if (ear < earThreshold) {
      isDrowsy = true;
      reasons.add('Low EAR');
    }
    if (mar > 0.75) {
      isDrowsy = true;
      reasons.add('High MAR');
    }
    _metricsController.add(BlinkMetrics(
      ear: ear,
      mar: mar,
      isDrowsy: isDrowsy,
      alertReasons: reasons,
    ));
  }

  InputImage? _convertToInputImage(CameraImage image, CameraController controller) {
    final format = InputImageFormatValue.fromRawValue(image.format.raw) ?? InputImageFormat.nv21;
    final rotation = InputImageRotationValue.fromRawValue(controller.description.sensorOrientation) ?? InputImageRotation.rotation0deg;
    final bytes = _concatenatePlanes(image.planes);

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  List<math.Point<double>> _extractContour(Face face, FaceContourType type) {
    final raw = face.contours[type]?.points ?? const [];
    return raw
        .map((p) => math.Point<double>(p.x.toDouble(), p.y.toDouble()))
        .toList();
  }

  double _eyeAspectRatio(
    List<math.Point<double>> leftEyePoints,
    List<math.Point<double>> rightEyePoints,
  ) {
    double ear(List<math.Point<double>> eye) {
      double distance(math.Point<double> a, math.Point<double> b) {
        final dx = a.x - b.x;
        final dy = a.y - b.y;
        return math.sqrt(dx * dx + dy * dy);
      }
      final A = distance(eye[1], eye[5]);
      final B = distance(eye[2], eye[4]);
      final C = distance(eye[0], eye[3]);
      return (A + B) / (2.0 * C);
    }

    return (ear(leftEyePoints) + ear(rightEyePoints)) / 2.0;
  }

  double _mouthAspectRatio(
    List<math.Point<double>> upperLip,
    List<math.Point<double>> lowerLip,
  ) {
    double distance(math.Point<double> a, math.Point<double> b) {
      final dx = a.x - b.x;
      final dy = a.y - b.y;
      return math.sqrt(dx * dx + dy * dy);
    }
    final vertical = distance(upperLip[2], lowerLip[2]) + distance(upperLip[3], lowerLip[3]);
    final horizontal = distance(upperLip.first, upperLip.last);
    return vertical / (2.0 * horizontal);
  }

  Uint8List _concatenatePlanes(List<Plane> planes) {
    final WriteBuffer allBytes = WriteBuffer();
    for (final Plane plane in planes) {
      allBytes.putUint8List(plane.bytes);
    }
    return allBytes.done().buffer.asUint8List();
  }

  CameraController? get cameraController => _cameraController;
}