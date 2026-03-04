import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// DriveModeService simulates detection and handles alerting + logging.
class DriveModeService {
  DriveModeService._();
  static final DriveModeService instance = DriveModeService._();

  final _firestore = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;
  Timer? _heartbeatTimer;

  /// Exposed status message for UI (e.g. SnackBar/toast).
  /// Updated on key events: start/stop, permission issues, location updates.
  final ValueNotifier<String?> statusMessage = ValueNotifier<String?>(null);

  // Demo/config flags
  bool includeLocation = true;
  

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    includeLocation = prefs.getBool('drive_includeLocation') ?? true;
  }

  Future<void> setIncludeLocation(bool v) async {
    includeLocation = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('drive_includeLocation', v);
  }

  bool get isRunning => _heartbeatTimer != null;

  /// Start simulated detection loop.
  void start({bool writeFlag = true}) {
    if (_heartbeatTimer != null) return;

    statusMessage.value = 'Drive Mode started. Attempting to send live location.';

    // Mark drive mode as active for this user.
    if (writeFlag) {
      _setDriveModeFlag(true);
    }

    // Start heartbeat location updates (best-effort) every 12 seconds.
    _heartbeatTimer ??= Timer.periodic(
      const Duration(seconds: 12),
      (_) => _updateLiveStatus(),
    );
  }

  void stop({bool writeFlag = true}) {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    statusMessage.value = 'Drive Mode stopped.';
    // Mark drive mode as inactive for this user.
    if (writeFlag) {
      _setDriveModeFlag(false);
    }
  }
  
  Future<void> _setDriveModeFlag(bool active) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .set({'driveMode': active}, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      // Log the code/message into the status stream so long-running sessions
      // can see why updates fail (for example, permission-denied vs unavailable).
      statusMessage.value =
          'DriveMode flag error: \'${e.code}\' ${e.message ?? ''}'.trim();
    } catch (e) {
      statusMessage.value = 'DriveMode flag error: $e';
    }
  }

  Future<Position?> _safeGetPosition() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever ||
        permission == LocationPermission.denied) {
      statusMessage.value =
          'Location permission denied. Enable location access for AutoAlert.';
      return null;
    }
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      statusMessage.value =
          'Location services are disabled. Turn on GPS to send your location.';
      return null;
    }
    return Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.low);
  }

  Future<void> _updateLiveStatus() async {
    // Only update on mobile platforms
    final isMobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (!isMobile) return;

    if (!includeLocation) return; // respect settings

    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    try {
      final pos = await _safeGetPosition();
      if (pos == null) return;

      final statusRef = _firestore
          .collection('users')
          .doc(uid)
          .collection('status')
          .doc('live');
      await statusRef.set({
        'lat': pos.latitude,
        'lng': pos.longitude,
        'speed': pos.speed, // m/s
        'heading': pos.heading, // degrees
        'updatedAt': Timestamp.now(),
      }, SetOptions(merge: true));
      statusMessage.value = 'Live location updated.';
    } catch (e) {
      // Show the actual error in the toast/SnackBar so it can be diagnosed.
      statusMessage.value = 'Live location error: $e';
    }
  }
}
