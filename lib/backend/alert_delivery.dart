import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Handles delivering alerts to other parties (e.g., admin/control center or relatives).
/// For now, writes to a public collection that can be consumed by an admin console.
class AlertDeliveryService {
  AlertDeliveryService._();
  static final AlertDeliveryService instance = AlertDeliveryService._();

  final _firestore = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;

  /// Publish a critical alert snapshot to a global collection.
  Future<void> publishCriticalAlert({double? lat, double? lng}) async {
    final user = _auth.currentUser;
    if (user == null) return;
    final doc = {
      'uid': user.uid,
      'email': user.email,
      'timestamp': Timestamp.now(),
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      'message': 'Critical fatigue detected',
      'source': 'mobile_app',
    };
    try {
      await _firestore.collection('criticalAlertsFeed').add(doc);
    } on FirebaseException catch (e) {
      // For diagnostics in long-running sessions, print the failure code.
      // The UI can read this from logs or you can extend this service to
      // expose a ValueNotifier similar to DriveModeService.
      // ignore: avoid_print
      print('publishCriticalAlert Firestore error: code=${e.code} message=${e.message}');
    } catch (e) {
      // ignore: avoid_print
      print('publishCriticalAlert error: $e');
    }
  }
}
