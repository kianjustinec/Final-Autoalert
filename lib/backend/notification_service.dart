import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/foundation.dart';

bool _supportsLocalNotifications() {
  if (kIsWeb) return false;
  // Supported on: Android, iOS, macOS, Linux. Not on Windows.
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
    case TargetPlatform.linux:
      return true;
    default:
      return false; // windows/fuschia/web
  }
}

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    if (!_supportsLocalNotifications()) {
      _initialized = true; // treat as initialized but no-ops
      return;
    }
    final androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    final iosSettings = DarwinInitializationSettings();
    final initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    await _plugin.initialize(initSettings);

    // Request runtime notification permission where applicable
    if (!kIsWeb) {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImpl?.requestNotificationsPermission();

      final iosImpl = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      await iosImpl?.requestPermissions(alert: true, badge: true, sound: true);
    }
    _initialized = true;
  }

  static final AndroidNotificationDetails _eventAndroid =
      AndroidNotificationDetails(
        'fatigue_events',
        'Fatigue Events',
        channelDescription: 'Notifications for driver fatigue detections',
        importance: Importance.high,
        priority: Priority.high,
      );
  static final AndroidNotificationDetails _criticalAndroid =
      AndroidNotificationDetails(
        'critical_alerts',
        'Critical Alerts',
        channelDescription: 'Critical alerts when fatigue persists',
        importance: Importance.max,
        priority: Priority.max,
      );

  Future<void> showEvent({required String title, required String body}) async {
    if (!_initialized || !_supportsLocalNotifications()) return;
    await _plugin.show(
      1001,
      title,
      body,
      NotificationDetails(
        android: _eventAndroid,
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }

  Future<void> showCritical({
    required String title,
    required String body,
  }) async {
    if (!_initialized || !_supportsLocalNotifications()) return;
    await _plugin.show(
      2001,
      title,
      body,
      NotificationDetails(
        android: _criticalAndroid,
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }
}
