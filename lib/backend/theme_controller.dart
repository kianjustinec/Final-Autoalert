import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeController {
  ThemeController._();
  static final ThemeController instance = ThemeController._();

  final ValueNotifier<ThemeMode> driverMode = ValueNotifier(ThemeMode.dark);
  final ValueNotifier<ThemeMode> relativeMode = ValueNotifier(ThemeMode.dark);

  static const _driverKey = 'driver_theme_mode';
  static const _relativeKey = 'relative_theme_mode';

  late final ThemeData _lightTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.indigo,
      brightness: Brightness.light,
    ),
  );

  late final ThemeData _darkTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.indigo,
      brightness: Brightness.dark,
    ),
    scaffoldBackgroundColor: const Color(0xFF002557),
    textTheme: const TextTheme(bodyMedium: TextStyle(color: Colors.white)),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
  );

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    driverMode.value = _decode(prefs.getString(_driverKey));
    relativeMode.value = _decode(prefs.getString(_relativeKey));
  }

  ThemeData get lightTheme => _lightTheme;
  ThemeData get darkTheme => _darkTheme;

  ThemeData themeForMode(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return _lightTheme;
      case ThemeMode.dark:
        return _darkTheme;
      case ThemeMode.system:
        final brightness =
            WidgetsBinding.instance.platformDispatcher.platformBrightness;
        return brightness == Brightness.light ? _lightTheme : _darkTheme;
    }
  }

  Future<void> setDriverTheme(ThemeMode mode) async {
    driverMode.value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_driverKey, _encode(mode));
  }

  Future<void> setRelativeTheme(ThemeMode mode) async {
    relativeMode.value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_relativeKey, _encode(mode));
  }

  ThemeMode _decode(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }

  String _encode(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }
}
