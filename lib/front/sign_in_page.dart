import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../backend/auth_services.dart';
import 'forgot_password.dart';

// Local friendly error messages for sign-in
String _friendlySignInError(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-email':
        return 'Account data looks invalid.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'user-not-found':
        return 'No account found for that ID number.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
    }
    return error.message ?? 'Authentication error (${error.code}).';
  }
  return 'Something went wrong. Please try again.';
}
// moved import above

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _formKey = GlobalKey<FormState>();
  final _idNumber = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _rememberMe = false;

  static const _prefsRememberMeKey = 'remember_me';
  static const _prefsRememberedIdKey = 'remembered_id_number';

  @override
  void initState() {
    super.initState();
    _loadRememberMe();
  }

  Future<void> _loadRememberMe() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final remember = prefs.getBool(_prefsRememberMeKey) ?? false;
      final rememberedId = (prefs.getString(_prefsRememberedIdKey) ?? '').trim();

      if (!mounted) return;
      setState(() {
        _rememberMe = remember;
        if (remember && rememberedId.isNotEmpty) {
          _idNumber.text = rememberedId;
        }
      });

      // If the user is already authenticated, FirebaseAuth will keep the
      // session across app restarts. In that case, skip this screen.
      if (remember && authServices.value.currentUser != null && mounted) {
        Navigator.pushReplacementNamed(context, '/home');
      }
    } catch (_) {
      // Best-effort only.
    }
  }

  Future<void> _setRememberMe(bool value) async {
    setState(() => _rememberMe = value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsRememberMeKey, value);
      if (!value) {
        await prefs.remove(_prefsRememberedIdKey);
      }
    } catch (_) {
      // Best-effort only.
    }
  }

  @override
  void dispose() {
    _idNumber.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Signing in…')));
      try {
        await authServices.value.signInWithIdNumberAndEnrich(
          idNumber: _idNumber.text.trim(),
          password: _password.text,
        );
        if (!mounted) return;

        // Persist only non-sensitive data.
        // Do NOT store passwords in SharedPreferences.
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(_prefsRememberMeKey, _rememberMe);
          if (_rememberMe) {
            await prefs.setString(
              _prefsRememberedIdKey,
              _idNumber.text.trim(),
            );
          } else {
            await prefs.remove(_prefsRememberedIdKey);
          }
        } catch (_) {}

        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        Navigator.pushReplacementNamed(context, '/home');
      } on Exception catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sign in failed: ${_friendlySignInError(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const spacing = SizedBox(height: 14);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    const SizedBox(height: 24),
                    Image.asset('assets/AutoAlert.png', height: 200),
                    const SizedBox(height: 24),

                    // ID Number (6-digit)
                    TextFormField(
                      controller: _idNumber,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'ID Number',
                        prefixIcon: Icon(Icons.badge_outlined),
                        hintText: 'e.g. 123456',
                      ),
                      validator: (v) {
                        final s = (v ?? '').trim();
                        if (s.isEmpty) return 'ID Number is required';
                        if (!RegExp(r'^\d{6}$').hasMatch(s)) {
                          return 'Enter 6 digits';
                        }
                        return null;
                      },
                    ),
                    spacing,

                    // Password
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure ? Icons.visibility_off : Icons.visibility,
                          ),
                        ),
                      ),
                      validator: (v) {
                        if (v == null || v.isEmpty) {
                          return 'Password is required';
                        }
                        if (v.length < 6) return 'Minimum 6 characters';
                        return null;
                      },
                    ),

                    // Row converted to Wrap to avoid overflow on narrow layouts (e.g. tests)
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: _rememberMe,
                              onChanged:
                                  (v) => _setRememberMe((v ?? false) == true),
                            ),
                            const Text('Remember me'),
                          ],
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(
                            context,
                          ).push(ForgotPasswordPage.route()),
                          child: const Text('Forgot password?'),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _submit,
                        child: const Text('Sign In'),
                      ),
                    ),

                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.person_add_alt),
                      onPressed: () => Navigator.pushNamed(context, '/signup'),
                      label: const Text('Create an account'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
