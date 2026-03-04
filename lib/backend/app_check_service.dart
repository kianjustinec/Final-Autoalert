import 'dart:async';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Centralized helper for managing Firebase App Check tokens.
///
/// Once App Check is activated, Firebase SDK calls automatically attach the
/// token. This service is useful when you need to forward the token to custom
/// backends (for example, via REST headers) or when you want to prefetch the
/// token up-front.
class AppCheckService {
  AppCheckService._();

  static final AppCheckService instance = AppCheckService._();

  final FirebaseAppCheck _appCheck = FirebaseAppCheck.instance;

  String? _cachedToken;
  DateTime? _lastFetch;
  Future<String?>? _inFlight;

  static const Duration _maxTokenAge = Duration(minutes: 5);

  static const bool _disableAppCheck = bool.fromEnvironment(
    'DISABLE_FIREBASE_APP_CHECK',
    defaultValue: false,
  );

  /// Ensure a token is available and return it. When [forceRefresh] is true the
  /// token will be reissued even if a recent cached value exists.
  Future<String?> getToken({bool forceRefresh = false}) async {
    if (_disableAppCheck) {
      if (kDebugMode) {
        debugPrint('[AppCheck] getToken skipped (disabled)');
      }
      return null;
    }
    if (!forceRefresh && _cachedToken != null && _lastFetch != null) {
      final age = DateTime.now().difference(_lastFetch!);
      if (age <= _maxTokenAge) {
        return _cachedToken;
      }
    }

    if (!forceRefresh && _inFlight != null) {
      return _inFlight!;
    }

    final completer = Completer<String?>();
    _inFlight = completer.future;
    try {
      final token = await _appCheck.getToken(forceRefresh);
      _cachedToken = token;
      _lastFetch = DateTime.now();
      completer.complete(token);
      return token;
    } catch (err) {
      if (kDebugMode) {
        debugPrint('[AppCheck] Failed to fetch token: $err');
        final debugToken = _extractDebugToken(err.toString());
        if (debugToken != null) {
          debugPrint(
            '[AppCheck] Register this debug token in Firebase console: '
            '$debugToken',
          );
        }
      }
      // Complete the in-flight future with null so callers don't get an
      // unhandled exception (especially when prefetching with unawaited).
      completer.complete(null);
      return null;
    } finally {
      _inFlight = null;
    }
  }

  String? _extractDebugToken(String message) {
    final match = RegExp(
      r'Debug (?:token|Token)\s*[:=]\s*\"?([A-Za-z0-9_-]+)',
    ).firstMatch(message);
    return match?.group(1);
  }

  /// Convenience helper to force a token refresh.
  Future<String?> refreshToken() => getToken(forceRefresh: true);

  /// Returns headers containing the current App Check token (if available).
  /// Useful for calling custom HTTPS endpoints that validate App Check tokens.
  Future<Map<String, String>> buildAuthHeaders({
    bool forceRefresh = false,
  }) async {
    final token = await getToken(forceRefresh: forceRefresh);
    if (token == null || token.isEmpty) {
      return const {};
    }
    return {'X-Firebase-AppCheck': token};
  }

  /// Non-blocking prefetch to warm the token cache early in app startup.
  void prefetch() {
    if (_disableAppCheck) {
      if (kDebugMode) {
        debugPrint('[AppCheck] prefetch skipped (disabled)');
      }
      return;
    }
    unawaited(
      getToken().catchError((err, stack) {
        if (kDebugMode) {
          debugPrint('[AppCheck] Prefetch failed: $err');
        }
        return null;
      }),
    );
  }

  // For Android emulator: read the debug token system property via
  // a MethodChannel (see android/app/src/.../MainActivity.kt) to help
  // diagnose setup.
  static const MethodChannel _channel = MethodChannel(
    'auto.alert.capstone/app_check',
  );

  Future<String?> readAndroidDebugTokenProp() async {
    try {
      final value = await _channel.invokeMethod<String>('getDebugTokenProp');
      return (value == null || value.isEmpty) ? null : value;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AppCheck] readAndroidDebugTokenProp failed: $e');
      }
      return null;
    }
  }
}
