import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../backend/face_detector_service.dart';

class DrowsinessMonitorPage extends StatefulWidget {
  const DrowsinessMonitorPage({super.key});

  @override
  State<DrowsinessMonitorPage> createState() => _DrowsinessMonitorPageState();
}

class _DrowsinessMonitorPageState extends State<DrowsinessMonitorPage> {
  final FaceDetectorService _service = FaceDetectorService();
  StreamSubscription<BlinkMetrics>? _subscription;
  BlinkMetrics? _latestMetrics;
  bool _initializing = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _service.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        setState(() {
          _error = 'Camera permission is required to monitor drowsiness.';
          _initializing = false;
        });
        return;
      }

      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() {
          _error = 'No available cameras were detected on this device.';
          _initializing = false;
        });
        return;
      }

      final CameraDescription camera = cameras.firstWhere(
        (cam) => cam.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      await _service.initialize(camera);

      _subscription = _service.metricsStream.listen((metrics) {
        if (!mounted) return;
        setState(() => _latestMetrics = metrics);
      });

      if (!mounted) return;
      setState(() => _initializing = false);
    } catch (err) {
      setState(() {
        _error = 'Failed to initialize camera: $err';
        _initializing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cameraController = _service.cameraController;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver Drowsiness Monitor'),
      ),
      body: _initializing
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorView(message: _error!)
              : cameraController == null || !cameraController.value.isInitialized
                  ? const _ErrorView(message: 'Camera is not ready yet.')
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        CameraPreview(cameraController),
                        _MetricsOverlay(metrics: _latestMetrics),
                      ],
                    ),
    );
  }
}

class _MetricsOverlay extends StatelessWidget {
  const _MetricsOverlay({required this.metrics});

  final BlinkMetrics? metrics;

  @override
  Widget build(BuildContext context) {
    final BlinkMetrics? data = metrics;
    final bool isDrowsy = data?.isDrowsy ?? false;
    final theme = Theme.of(context);

    return Column(
      children: [
        if (isDrowsy)
          Container(
                color: Colors.red.withValues(alpha: 0.75),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DROWSINESS DETECTED',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  data!.alertReasons.join(' • '),
                  style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white),
                ),
              ],
            ),
          ),
        const Spacer(),
        Container(
          width: double.infinity,
              color: Colors.black.withValues(alpha: 0.5),
          padding: const EdgeInsets.all(12),
          child: DefaultTextStyle(
            style: theme.textTheme.bodyLarge!
                .copyWith(color: Colors.white, fontWeight: FontWeight.w600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('EAR: ${data?.ear.toStringAsFixed(3) ?? '--'}'),
                const SizedBox(height: 4),
                Text('MAR: ${data?.mar.toStringAsFixed(3) ?? '--'}'),
                if (data == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Face not detected. Please align your face with the camera.',
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.warning_rounded, size: 48, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}
