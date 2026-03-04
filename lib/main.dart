import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'front/sign_in_page.dart';
import 'front/sign_up_page.dart';
import 'front/driver_home_page.dart';
import 'front/relative_home_page.dart';
import 'front/settings_page.dart';
import 'front/profile_page.dart';
import 'front/about_page.dart';
import 'front/fatigue_log_page.dart';
import 'front/drowsiness_monitor_page.dart';
import 'dart:async';
import 'backend/notification_service.dart';
import 'backend/theme_controller.dart';
import 'backend/auth_services.dart';
import 'backend/app_check_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const bool _disableAppCheck = bool.fromEnvironment(
  'DISABLE_FIREBASE_APP_CHECK',
  defaultValue: false,
);

const bool _debugAppCheckOverride = bool.fromEnvironment(
  'USE_FIREBASE_APP_CHECK_DEBUG',
  defaultValue: false,
);

const bool _playIntegrityOverride = bool.fromEnvironment(
  'USE_FIREBASE_APP_CHECK_PLAY_INTEGRITY',
  defaultValue: false,
);

bool _shouldUseDebugAppCheckProvider() {
  if (_debugAppCheckOverride) {
    if (kDebugMode) {
      debugPrint(
        '[AppCheck] Debug provider forced via '
        'USE_FIREBASE_APP_CHECK_DEBUG',
      );
    }
    return true;
  }
  if (_playIntegrityOverride) {
    if (kDebugMode) {
      debugPrint(
        '[AppCheck] Play Integrity forced via '
        'USE_FIREBASE_APP_CHECK_PLAY_INTEGRITY',
      );
    }
    return false;
  }
  if (kReleaseMode) {
    if (kDebugMode) {
      debugPrint('[AppCheck] Release build – using Play Integrity');
    }
    return false;
  }
  if (kIsWeb) {
    if (kDebugMode) {
      debugPrint('[AppCheck] Web platform – debug provider disabled');
    }
    return false;
  }
  final isAndroid = defaultTargetPlatform == TargetPlatform.android;
  if (kDebugMode) {
    debugPrint(
      '[AppCheck] defaultTargetPlatform=$defaultTargetPlatform '
      '=> ${isAndroid ? 'using debug provider' : 'Play Integrity'}',
    );
  }
  return isAndroid;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  if (_disableAppCheck) {
    if (kDebugMode) {
      debugPrint('[AppCheck] DISABLED via DISABLE_FIREBASE_APP_CHECK');
    }
  } else {
    final useDebugProvider = _shouldUseDebugAppCheckProvider();
    if (kDebugMode) {
      debugPrint(
        '[AppCheck] Activating provider: '
        '${useDebugProvider ? 'debug' : 'playIntegrity'}',
      );
    }
    await FirebaseAppCheck.instance.activate(
      androidProvider: useDebugProvider
          ? AndroidProvider.debug
          : AndroidProvider.playIntegrity,
    );
  }
  await NotificationService.instance.init();
  await ThemeController.instance.init();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    // Try to read and log the emulator debug token system property before
    // App Check tries to fetch a token. This helps confirm the value that
    // should be registered in Firebase Console for debug builds.
    if (!_disableAppCheck &&
        defaultTargetPlatform == TargetPlatform.android &&
        kDebugMode) {
      unawaited(() async {
        final prop = await AppCheckService.instance.readAndroidDebugTokenProp();
        if (prop != null && prop.isNotEmpty) {
          debugPrint('[AppCheck] ANDROID debug_token system prop: $prop');
        } else {
          debugPrint('[AppCheck] ANDROID debug_token system prop: <empty>');
        }
      }());
    }
    if (!_disableAppCheck && kDebugMode) {
      _sub = FirebaseAppCheck.instance.onTokenChange.listen((token) {
        if (token == null || token.isEmpty) {
          debugPrint('[AppCheck] onTokenChange issued empty token');
          return;
        }
        debugPrint('[AppCheck] onTokenChange received token: $token');
        if (_shouldUseDebugAppCheckProvider()) {
          debugPrint(
            '[AppCheck] Register this debug token in Firebase console '
            'if App Check enforcement is enabled.',
          );
        }
      });
    }
    if (!_disableAppCheck) {
      AppCheckService.instance.prefetch();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AutoAlert',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: ThemeController.instance.lightTheme,
      darkTheme: ThemeController.instance.darkTheme,
      initialRoute: '/',
      navigatorKey: navigatorKey,
      routes: {
        '/': (_) => const SignInPage(),
        '/signup': (_) => const SignUpPage(),
        '/home': (_) => const _RoleAwareHome(),
        '/settings': (_) => const SettingsPage(),
        '/profile': (_) => const ProfilePage(),
        '/about': (_) => const AboutPage(),
        // For '/fatigue-log', we may optionally receive a driverUid in arguments.
        '/fatigue-log': (ctx) {
          final args = ModalRoute.of(ctx)?.settings.arguments;
          String? driverUid;
          if (args is String) {
            driverUid = args;
          } else if (args is Map && args['driverUid'] is String) {
            driverUid = args['driverUid'] as String;
          }
          return FatigueLogPage(driverUid: driverUid);
        },
        '/drowsiness-monitor': (_) => const DrowsinessMonitorPage(),
      },
      // No dynamic routes needed for reset; using email link flow only.
    );
  }
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class _RoleAwareHome extends StatelessWidget {
  const _RoleAwareHome();

  @override
  Widget build(BuildContext context) {
    // Read current user doc to decide which home to show
    final user = authServices.value.currentUser;
    if (user == null) {
      return const SignInPage();
    }
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final data = snap.data?.data() ?? const {};
        final type = (data['userType'] as String?) ?? 'driver';
        if (type == 'relative') return const RelativeHomePage();
        return const DriverHomePage();
      },
    );
  }
}
