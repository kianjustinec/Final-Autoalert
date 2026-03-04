import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../backend/auth_services.dart';
import '../backend/theme_controller.dart';
import '../backend/role_theme_scope.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static String _themeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return 'Match system';
      case ThemeMode.dark:
        return 'Dark';
      case ThemeMode.light:
        return 'Light';
    }
  }

  @override
  Widget build(BuildContext context) {
    return RoleThemeScope(
      builder: (ctx, isDriver, mode) {
        final uid = authServices.value.currentUser?.uid;
        if (uid == null) {
          return const Scaffold(body: Center(child: Text('Not signed in.')));
        }

        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            children: [
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.color_lens_outlined),
                title: Text(
                  isDriver ? 'Driver home theme' : 'Relative home theme',
                ),
                subtitle: Text(
                  '${_themeLabel(mode)} · applies only to your home screen',
                ),
                onTap: () async {
                  final selected = await showModalBottomSheet<ThemeMode>(
                    context: ctx,
                    showDragHandle: true,
                    builder: (ctx) {
                      Widget option(ThemeMode m, String label, IconData icon) {
                        final active = mode == m;
                        return ListTile(
                          leading: Icon(icon),
                          title: Text(label),
                          trailing: active
                              ? const Icon(Icons.check, color: Colors.green)
                              : null,
                          onTap: () => Navigator.of(ctx).pop(m),
                        );
                      }

                      return SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            option(
                              ThemeMode.system,
                              'Match system',
                              Icons.brightness_auto,
                            ),
                            option(ThemeMode.light, 'Light', Icons.light_mode),
                            option(ThemeMode.dark, 'Dark', Icons.dark_mode),
                            const SizedBox(height: 8),
                          ],
                        ),
                      );
                    },
                  );
                  if (selected == null) return;
                  if (isDriver) {
                    await ThemeController.instance.setDriverTheme(selected);
                  } else {
                    await ThemeController.instance.setRelativeTheme(selected);
                  }
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.delete_forever, color: Colors.red),
                title: const Text('Delete account'),
                subtitle: const Text('Permanently remove your data'),
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(ctx);
                  final navigator = Navigator.of(ctx);
                  final user = authServices.value.currentUser;
                  if (user == null) return;
                  final email = user.email ?? '';
                  final confirmed = await showDialog<bool>(
                    context: ctx,
                    builder: (ctx) {
                      final pwdCtrl = TextEditingController();
                      bool obscure = true;
                      return StatefulBuilder(
                        builder: (ctx, setSt) => AlertDialog(
                          title: const Text('Delete Account'),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'This will permanently remove your profile, linked data, and revoke access. This cannot be undone.',
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                initialValue: email,
                                readOnly: true,
                                decoration: const InputDecoration(
                                  labelText: 'Email',
                                  prefixIcon: Icon(Icons.email_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: pwdCtrl,
                                obscureText: obscure,
                                decoration: InputDecoration(
                                  labelText: 'Password (re-auth required)',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    onPressed: () =>
                                        setSt(() => obscure = !obscure),
                                    icon: Icon(
                                      obscure
                                          ? Icons.visibility_off
                                          : Icons.visibility,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.red.shade700,
                              ),
                              onPressed: () {
                                if (pwdCtrl.text.isEmpty) return;
                                Navigator.of(ctx).pop(true);
                              },
                              icon: const Icon(Icons.delete),
                              label: const Text('Delete'),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                  if (!ctx.mounted) return;
                  if (confirmed != true) return;

                  String password = '';
                  password =
                      await showDialog<String>(
                        context: ctx,
                        builder: (ctx) {
                          final pwd = TextEditingController();
                          bool obs = true;
                          return StatefulBuilder(
                            builder: (ctx, setSt) => AlertDialog(
                              title: const Text('Confirm Password'),
                              content: TextField(
                                controller: pwd,
                                obscureText: obs,
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    onPressed: () => setSt(() => obs = !obs),
                                    icon: Icon(
                                      obs
                                          ? Icons.visibility_off
                                          : Icons.visibility,
                                    ),
                                  ),
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(''),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.of(ctx).pop(pwd.text),
                                  child: const Text('Continue'),
                                ),
                              ],
                            ),
                          );
                        },
                      ) ??
                      '';
                  if (!ctx.mounted) return;
                  if (password.isEmpty) return;

                  messenger.showSnackBar(
                    const SnackBar(content: Text('Deleting account…')),
                  );
                  try {
                    await authServices.value.deleteAccount(
                      email: email,
                      password: password,
                    );
                    if (!ctx.mounted) return;
                    messenger.showSnackBar(
                      const SnackBar(content: Text('Account deleted')),
                    );
                    navigator.pushNamedAndRemoveUntil('/', (r) => false);
                  } on FirebaseAuthException catch (e) {
                    if (!ctx.mounted) return;
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          e.code == 'wrong-password'
                              ? 'Incorrect password.'
                              : 'Deletion failed: ${e.code}',
                        ),
                      ),
                    );
                  } catch (e) {
                    if (!ctx.mounted) return;
                    messenger.showSnackBar(
                      const SnackBar(content: Text('Failed to delete account')),
                    );
                  }
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.lock_reset),
                title: const Text('Change password'),
                subtitle: const Text('Send a reset link to your email'),
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(ctx);
                  final email = authServices.value.currentUser?.email;
                  if (email == null || email.isEmpty) {
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('No email found for account'),
                      ),
                    );
                    return;
                  }
                  try {
                    await authServices.value.resetPassword(email: email);
                    if (!ctx.mounted) return;
                    messenger.showSnackBar(
                      SnackBar(content: Text('Reset email sent to $email')),
                    );
                  } catch (e) {
                    if (!ctx.mounted) return;
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Failed to send reset email'),
                      ),
                    );
                  }
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('About app'),
                subtitle: const Text('Version and build info'),
                onTap: () {
                  showAboutDialog(
                    context: ctx,
                    applicationIcon: const FlutterLogo(),
                    applicationName: 'AutoAlert',
                    applicationVersion: '1.0.0+1',
                    children: const [
                      Text(
                        'VigilEyeZzZzZz – Driver Fatigue Detection and Alert System',
                      ),
                    ],
                  );
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.red),
                title: const Text('Sign out'),
                onTap: () async {
                  final nav = Navigator.of(ctx);
                  try {
                    await authServices.value.signOut();
                  } catch (_) {}
                  nav.pushNamedAndRemoveUntil('/', (r) => false);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
