import 'package:flutter/material.dart';

import '../backend/role_theme_scope.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return RoleThemeScope(
      builder: (ctx, isDriver, mode) => Scaffold(
        appBar: AppBar(title: const Text('About')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text(
                'AutoAlert',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 6),
              Text('Version 1.0.0'),
              SizedBox(height: 16),
              Text(
                'AutoAlert helps drivers toggle a Drive Mode quickly and provides simple account management.',
              ),
              SizedBox(height: 24),
              Text('Contact'),
              SizedBox(height: 6),
              SelectableText('autoalert011@gmail.com'),
            ],
          ),
        ),
      ),
    );
  }
}
