import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'auth_services.dart';
import 'theme_controller.dart';

typedef RoleThemeBuilder =
    Widget Function(BuildContext context, bool isDriver, ThemeMode mode);

class RoleThemeScope extends StatelessWidget {
  const RoleThemeScope({super.key, required this.builder});

  final RoleThemeBuilder builder;

  @override
  Widget build(BuildContext context) {
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) {
      final fallbackMode = ThemeController.instance.driverMode.value;
      final theme = ThemeController.instance.themeForMode(fallbackMode);
      return Theme(
        data: theme,
        child: Builder(builder: (ctx) => builder(ctx, true, fallbackMode)),
      );
    }

    final userDoc = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots();

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: userDoc,
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        final isDriver = (data?['userType'] as String?) != 'relative';
        final listenable = isDriver
            ? ThemeController.instance.driverMode
            : ThemeController.instance.relativeMode;

        return ValueListenableBuilder<ThemeMode>(
          valueListenable: listenable,
          builder: (context, mode, _) {
            final theme = ThemeController.instance.themeForMode(mode);
            return Theme(
              data: theme,
              child: Builder(builder: (ctx) => builder(ctx, isDriver, mode)),
            );
          },
        );
      },
    );
  }
}
