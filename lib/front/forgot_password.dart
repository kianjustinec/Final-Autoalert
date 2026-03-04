import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../backend/feature_flags.dart';

import '../backend/auth_services.dart';
import 'forgot_password2.dart';

// Local friendly error messages for forgot password
String _friendlyForgotError(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-email':
        return 'That email address looks invalid.';
      case 'user-not-found':
        return 'The email entered is not registered to an account.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'invalid-phone-number':
        return 'That phone number looks invalid.';
      case 'missing-phone-number':
        return 'Enter the phone number linked to your account.';
    }
    return error.message ?? 'Authentication error (${error.code}).';
  }
  return 'Something went wrong. Please try again.';
}

enum _ResetMethod { email, sms }

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, this.onSubmit});

  final Future<void> Function(String email)? onSubmit;

  static Route<void> route({Future<void> Function(String email)? onSubmit}) {
    return MaterialPageRoute(
      builder: (_) => ForgotPasswordPage(onSubmit: onSubmit),
    );
  }

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _emailFocus = FocusNode();
  final _phoneCtrl = TextEditingController();
  final _phoneFocus = FocusNode();
  final _smsCodeCtrl = TextEditingController();

  String? _emailBackendError;
  String? _emailBackendErrorFor;
  String? _phoneBackendError;
  String? _phoneBackendErrorFor;

  _ResetMethod _method = kDisablePhoneVerification
      ? _ResetMethod.email
      : _ResetMethod.email;
  int? _forceResendToken;

  bool _submitting = false;
  static const int _maxAttempts = 5;
  static const Duration _cooldown = Duration(seconds: 60);
  int _attempts = 0;
  DateTime? _cooldownUntil;

  String? _emailSuggestion; // optional suggested correction

  @override
  void dispose() {
    _emailCtrl.dispose();
    _emailFocus.dispose();
    _phoneCtrl.dispose();
    _phoneFocus.dispose();
    _smsCodeCtrl.dispose();
    super.dispose();
  }

  String? _validateEmail(String? value) {
    final email = (value ?? '').trim();
    if (email.isEmpty) return 'Email is required';
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(email)) return 'Enter a valid email';
    if (_emailBackendError != null && email == _emailBackendErrorFor) {
      return _emailBackendError;
    }
    return null;
  }

  bool get _isInCooldown {
    if (_cooldownUntil == null) return false;
    return DateTime.now().isBefore(_cooldownUntil!);
  }

  int get _cooldownSecondsRemaining {
    if (!_isInCooldown) return 0;
    return _cooldownUntil!
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, _cooldown.inSeconds);
  }

  void _startCooldown() {
    setState(() {
      _cooldownUntil = DateTime.now().add(_cooldown);
    });
    // Tick UI every second while cooling down
    Future.doWhile(() async {
      if (!mounted) return false;
      if (!_isInCooldown) return false;
      await Future.delayed(const Duration(seconds: 1));
      if (mounted) setState(() {});
      return _isInCooldown;
    });
  }

  static const List<String> _commonDomains = <String>[
    'gmail.com',
    'yahoo.com',
    'outlook.com',
    'hotmail.com',
    'icloud.com',
    'yandex.com',
    'proton.me',
  ];

  int _levenshtein(String a, String b) {
    final m = a.length;
    final n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;
    final dp = List.generate(m + 1, (_) => List<int>.filled(n + 1, 0));
    for (int i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (int j = 0; j <= n; j++) {
      dp[0][j] = j;
    }
    for (int i = 1; i <= m; i++) {
      for (int j = 1; j <= n; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        dp[i][j] = [
          dp[i - 1][j] + 1,
          dp[i][j - 1] + 1,
          dp[i - 1][j - 1] + cost,
        ].reduce((v, e) => v < e ? v : e);
      }
    }
    return dp[m][n];
  }

  String? _suggestEmailCorrection(String email) {
    final at = email.indexOf('@');
    if (at <= 0 || at == email.length - 1) return null;
    final local = email.substring(0, at);
    final domain = email.substring(at + 1).toLowerCase();
    if (_commonDomains.contains(domain)) return null;
    int bestDist = 999;
    String? best;
    for (final d in _commonDomains) {
      final dist = _levenshtein(domain, d);
      if (dist < bestDist) {
        bestDist = dist;
        best = d;
      }
    }
    if (best != null && bestDist <= 2) return '$local@$best';
    return null;
  }

  void _updateEmailSuggestion() {
    final email = _emailCtrl.text.trim();
    if (email.contains('@')) {
      final suggestion = _suggestEmailCorrection(email);
      setState(() {
        _emailSuggestion = suggestion == email ? null : suggestion;
        if (_emailBackendError != null) {
          _emailBackendError = null;
          _emailBackendErrorFor = null;
        }
      });
    } else {
      setState(() {
        _emailSuggestion = null;
        if (_emailBackendError != null) {
          _emailBackendError = null;
          _emailBackendErrorFor = null;
        }
      });
    }
  }

  String? _validatePhone(String? value) {
    final phone = (value ?? '').trim();
    if (phone.isEmpty) return 'Phone number is required';
    final clean = phone.replaceAll(RegExp(r'[\s-]'), '');
    final pattern = RegExp(r'^(?:\+63\d{10}|0\d{10})$');
    if (!pattern.hasMatch(clean)) {
      return 'Enter 11 digits (09xxxxxxxxx) or +63 followed by 10 digits';
    }
    if (_phoneBackendError != null && phone == _phoneBackendErrorFor) {
      return _phoneBackendError;
    }
    return null;
  }

  String? _normalizePhone(String input) {
    final phone = input.trim().replaceAll(RegExp(r'[\s-]'), '');
    if (phone.startsWith('+63') && phone.length == 13) {
      return phone;
    }
    if (phone.startsWith('0') && phone.length == 11) {
      return '+63${phone.substring(1)}';
    }
    return null;
  }

  String? _toLocalPhone(String normalized) {
    if (normalized.startsWith('+63') && normalized.length == 13) {
      return '0${normalized.substring(3)}';
    }
    return null;
  }

  String get _primaryButtonLabel {
    if (_isInCooldown) {
      return _method == _ResetMethod.email
          ? 'Resend in ${_cooldownSecondsRemaining}s'
          : 'Resend code in ${_cooldownSecondsRemaining}s';
    }
    if (kDisablePhoneVerification) return 'Send reset email';
    return _method == _ResetMethod.email ? 'Send reset email' : 'Send SMS code';
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    if (_attempts >= _maxAttempts) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Too many attempts. Please wait a while and try again.',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }
    if (_isInCooldown) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Please wait ${_cooldownSecondsRemaining}s before trying again.',
          ),
        ),
      );
      return;
    }

    final form = _formKey.currentState;
    if (form == null) return;
    if (!form.validate()) {
      if (_method == _ResetMethod.email) {
        _emailFocus.requestFocus();
      } else {
        _phoneFocus.requestFocus();
      }
      return;
    }

    if (kDisablePhoneVerification || _method == _ResetMethod.email) {
      await _sendResetEmail();
    } else {
      await _sendSmsReset();
    }
  }

  Future<void> _sendResetEmail() async {
    final email = _emailCtrl.text.trim();
    setState(() {
      _submitting = true;
      _emailBackendError = null;
      _emailBackendErrorFor = null;
    });
    var emailExists = true;
    try {
      final match = await FirebaseFirestore.instance
          .collection('users')
          .where('email', isEqualTo: email)
          .limit(1)
          .get();
      emailExists = match.docs.isNotEmpty;
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') {
        emailExists = false;
        if (!mounted) {
          return;
        }
        setState(() {
          _submitting = false;
          _emailBackendError = _friendlyForgotError(e);
          _emailBackendErrorFor = email;
        });
        _formKey.currentState?.validate();
        _emailFocus.requestFocus();
        return;
      }
      // permission-denied: fall back to allowing the reset flow to proceed.
    }

    if (!emailExists) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _emailBackendError =
            'That email is not registered. Double-check and try again.';
        _emailBackendErrorFor = email;
      });
      _formKey.currentState?.validate();
      _emailFocus.requestFocus();
      return;
    }

    try {
      await authServices.value.resetPassword(email: email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Reset email sent. Check your inbox.')),
      );
      Navigator.of(context).pop();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.code == 'user-not-found'
                ? 'The email entered is not registered to an account.'
                : 'Failed to send reset link: ${_friendlyForgotError(e)}',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to send reset link: ${_friendlyForgotError(e)}',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) {
        _attempts++;
        _startCooldown();
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _sendSmsReset() async {
    final enteredPhone = _phoneCtrl.text.trim();
    final normalized = _normalizePhone(enteredPhone);
    if (normalized == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Enter a valid phone number.'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      _phoneFocus.requestFocus();
      return;
    }

    setState(() {
      _submitting = true;
      _phoneBackendError = null;
      _phoneBackendErrorFor = null;
    });

    var phoneExists = true;
    try {
      final users = FirebaseFirestore.instance.collection('users');
      final queries = <Future<QuerySnapshot<Map<String, dynamic>>>>[
        users.where('mobile', isEqualTo: normalized).limit(1).get(),
      ];
      final local = _toLocalPhone(normalized);
      if (local != null) {
        queries.add(users.where('mobile', isEqualTo: local).limit(1).get());
      }
      final results = await Future.wait(queries);
      phoneExists = results.any((snap) => snap.docs.isNotEmpty);
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _phoneBackendError = _friendlyForgotError(e);
          _phoneBackendErrorFor = enteredPhone;
        });
        _formKey.currentState?.validate();
        _phoneFocus.requestFocus();
        return;
      }
    }

    if (!phoneExists) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _phoneBackendError =
            'That phone number is not registered. Double-check and try again.';
        _phoneBackendErrorFor = enteredPhone;
      });
      _formKey.currentState?.validate();
      _phoneFocus.requestFocus();
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    try {
      if (kDisablePhoneVerification) {
        throw FirebaseAuthException(
          code: 'phone-disabled',
          message:
              'Phone verification is disabled in this build. Use email reset.',
        );
      }
      await authServices.value.firebaseAuth.verifyPhoneNumber(
        phoneNumber: normalized,
        timeout: const Duration(seconds: 60),
        forceResendingToken: _forceResendToken,
        verificationCompleted: (credential) async {
          await _signInWithPhoneCredential(credential);
        },
        verificationFailed: (error) {
          if (!mounted) return;
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Failed to send verification code: ${_friendlyForgotError(error)}',
              ),
              backgroundColor: errorColor,
            ),
          );
        },
        codeSent: (verificationId, resendToken) async {
          if (!mounted) return;
          _forceResendToken = resendToken;
          await _promptForSmsCode(verificationId);
        },
        codeAutoRetrievalTimeout: (_) {},
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Failed to send verification code: ${_friendlyForgotError(e)}',
            ),
            backgroundColor: errorColor,
          ),
        );
      }
    } finally {
      if (mounted) {
        _attempts++;
        _startCooldown();
        setState(() => _submitting = false);
      }
    }
  }

  Future<UserCredential?> _signInWithPhoneCredential(
    PhoneAuthCredential credential, {
    NavigatorState? dialogNavigator,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    final navigator = Navigator.of(context);
    try {
      final cred = await authServices.value.firebaseAuth.signInWithCredential(
        credential,
      );
      if (cred.additionalUserInfo?.isNewUser ?? false) {
        await cred.user?.delete();
        await authServices.value.signOut();
        if (mounted) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('No account is linked to that phone number yet.'),
            ),
          );
        }
        return null;
      }
      if (dialogNavigator != null) {
        try {
          if (dialogNavigator.canPop()) {
            dialogNavigator.pop();
          }
        } catch (_) {}
      }
      if (!mounted) return null;
      await navigator.push(
        MaterialPageRoute(
          builder: (_) =>
              ForgotPasswordChangePage(email: cred.user?.email ?? ''),
        ),
      );
      try {
        await authServices.value.signOut();
      } catch (_) {}
      return cred;
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_friendlyForgotError(e)),
            backgroundColor: errorColor,
          ),
        );
      }
      return null;
    }
  }

  Future<void> _promptForSmsCode(String verificationId) async {
    if (!mounted) return;
    _smsCodeCtrl.clear();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        bool localSubmitting = false;
        String? error;
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            Future<void> submit() async {
              final code = _smsCodeCtrl.text.trim();
              if (code.length < 6) {
                setStateDialog(() {
                  error = 'Enter the 6-digit code we sent to your phone.';
                });
                return;
              }
              final dialogNavigator = Navigator.of(dialogContext);
              setStateDialog(() {
                localSubmitting = true;
                error = null;
              });
              final credential = PhoneAuthProvider.credential(
                verificationId: verificationId,
                smsCode: code,
              );
              final result = await _signInWithPhoneCredential(
                credential,
                dialogNavigator: dialogNavigator,
              );
              if (result == null) {
                setStateDialog(() => localSubmitting = false);
              }
            }

            return AlertDialog(
              title: const Text('Enter verification code'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _smsCodeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: '6-digit code',
                      counterText: '',
                    ),
                    onSubmitted: (_) => submit(),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: localSubmitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: localSubmitting ? null : submit,
                  child: localSubmitting
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Verify'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Forgot Password')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_reset,
                      size: 64,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Reset your password',
                      style: theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    if (!kDisablePhoneVerification)
                      ToggleButtons(
                        isSelected: [
                          _method == _ResetMethod.email,
                          _method == _ResetMethod.sms,
                        ],
                        borderRadius: BorderRadius.circular(999),
                        constraints: const BoxConstraints(minHeight: 40),
                        onPressed: _submitting
                            ? null
                            : (index) {
                                setState(() {
                                  _method = _ResetMethod.values[index];
                                  _emailBackendError = null;
                                  _emailBackendErrorFor = null;
                                  _phoneBackendError = null;
                                  _phoneBackendErrorFor = null;
                                });
                                if (_method == _ResetMethod.email) {
                                  _phoneFocus.unfocus();
                                } else {
                                  _emailFocus.unfocus();
                                }
                              },
                        children: const [
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Text('Email'),
                          ),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Text('SMS'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Text(
                        kDisablePhoneVerification ||
                                _method == _ResetMethod.email
                            ? 'Enter your account email and we\'ll send you a password reset email with a link.'
                            : 'Enter the phone number linked to your account and we\'ll text you a 6-digit verification code.',
                        key: ValueKey(_method),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.textTheme.bodyMedium?.color?.withValues(
                            alpha: 0.8,
                          ),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (kDisablePhoneVerification ||
                        _method == _ResetMethod.email) ...[
                      TextFormField(
                        controller: _emailCtrl,
                        focusNode: _emailFocus,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          hintText: 'you@example.com',
                          prefixIcon: Icon(Icons.email_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: _validateEmail,
                        onChanged: (_) => _updateEmailSuggestion(),
                        onFieldSubmitted: (_) => _handleSubmit(),
                        enabled: !_submitting,
                      ),
                      if (_emailSuggestion != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            children: [
                              const Icon(Icons.tips_and_updates, size: 16),
                              TextButton(
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: () {
                                  final s = _emailSuggestion!;
                                  setState(() {
                                    _emailCtrl.text = s;
                                    _emailCtrl.selection =
                                        TextSelection.fromPosition(
                                          TextPosition(offset: s.length),
                                        );
                                    _emailSuggestion = null;
                                  });
                                },
                                child: Text('Did you mean $_emailSuggestion?'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ] else ...[
                      TextFormField(
                        controller: _phoneCtrl,
                        focusNode: _phoneFocus,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          labelText: 'Phone number',
                          hintText: '09xxxxxxxxx or +63xxxxxxxxxx',
                          prefixIcon: Icon(Icons.sms_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: _validatePhone,
                        onChanged: (_) {
                          if (_phoneBackendError != null) {
                            setState(() {
                              _phoneBackendError = null;
                              _phoneBackendErrorFor = null;
                            });
                          }
                        },
                        onFieldSubmitted: (_) => _handleSubmit(),
                        enabled: !_submitting,
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'We\'ll send the code to this number. Standard SMS rates may apply.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.textTheme.bodySmall?.color?.withValues(
                              alpha: 0.8,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: (_submitting || _isInCooldown)
                            ? null
                            : _handleSubmit,
                        child: _submitting
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(_primaryButtonLabel),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      child: const Text('Back to Sign In'),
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
