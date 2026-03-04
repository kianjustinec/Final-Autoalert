import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../backend/auth_services.dart';
import '../backend/db_service.dart';
import '../backend/feature_flags.dart';
// Home redirection happens after sign-in via /home role router.

// Local friendly error messages for sign-up
String _friendlySignUpError(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-email':
        return 'That email address looks invalid.';
      case 'email-already-in-use':
        return 'An account with this email already exists.';
      case 'weak-password':
        return 'Password is too weak. Use at least 6 characters.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
    }
    return error.message ?? 'Authentication error (${error.code}).';
  }
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return 'Permission denied saving your profile. Please contact support.';
      case 'unavailable':
        return 'Service temporarily unavailable. Please try again.';
      case 'already-exists':
        return 'That record already exists.';
    }
    return error.message ?? 'A Firebase error occurred (${error.code}).';
  }
  return 'Something went wrong. Please try again.';
}

String _friendlyPhoneLinkError(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-phone-number':
        return 'That phone number looks invalid.';
      case 'credential-already-in-use':
        return 'That phone number is already linked to another account.';
      case 'provider-already-linked':
        return 'This account already has a phone number linked.';
      case 'session-expired':
        return 'The SMS code has expired. Please request a new one.';
      case 'too-many-requests':
        return 'Too many verification attempts. Please wait a moment and try again.';
      case 'timeout':
        return 'Timed out waiting for the SMS code. Please try again.';
      case 'phone-cancelled':
        return 'Phone verification was cancelled.';
    }
    return error.message ?? 'Phone verification failed (${error.code}).';
  }
  return _friendlySignUpError(error);
}

enum UserType { driver, relative }

class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key});

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  final _formKey = GlobalKey<FormState>();

  // Controllers
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _idNumber = TextEditingController(); // auto-generated
  final _driverIdRef = TextEditingController(); // only for relatives
  final _mobile = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  UserType _userType = UserType.driver;
  bool _obscure1 = true;
  bool _obscure2 = true;
  bool _agree = false;

  final Set<String> _issuedIds = {};

  @override
  void initState() {
    super.initState();
    _generateIdForCurrentRole(); // generate on first load
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _idNumber.dispose();
    _driverIdRef.dispose();
    _mobile.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String _normalizePhoneForAuth(String input) {
    final trimmed = input.replaceAll(' ', '');
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.startsWith('+')) return trimmed;
    // Assume local PH format 09xxxxxxxxx
    if (trimmed.length == 11 && trimmed.startsWith('0')) {
      return '+63${trimmed.substring(1)}';
    }
    return trimmed;
  }

  Future<void> _ensurePhoneNumberLinked(User user, String phoneNumber) async {
    if (kDisablePhoneVerification) {
      // Skip phone linking when disabled.
      if (kDebugMode) {
        debugPrint('[SignUp] Phone verification disabled – skipping link');
      }
      return;
    }
    final completer = Completer<void>();
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      verificationCompleted: (credential) async {
        if (completer.isCompleted) return;
        try {
          await user.linkWithCredential(credential);
          completer.complete();
        } on FirebaseAuthException catch (e) {
          completer.completeError(e);
        } catch (e) {
          completer.completeError(e);
        }
      },
      verificationFailed: (exception) {
        if (!completer.isCompleted) {
          completer.completeError(exception);
        }
      },
      codeSent: (verificationId, resendToken) async {
        if (completer.isCompleted) return;
        if (!mounted) {
          completer.completeError(
            FirebaseAuthException(
              code: 'not-mounted',
              message: 'Sign up flow was interrupted.',
            ),
          );
          return;
        }
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Enter the SMS code sent to $phoneNumber')),
          );
        final code = await _promptForSmsCode(phoneNumber);
        if (completer.isCompleted) return;
        if (code == null) {
          completer.completeError(
            FirebaseAuthException(
              code: 'phone-cancelled',
              message: 'Phone verification was cancelled.',
            ),
          );
          return;
        }
        try {
          final credential = PhoneAuthProvider.credential(
            verificationId: verificationId,
            smsCode: code,
          );
          await user.linkWithCredential(credential);
          if (!completer.isCompleted) {
            completer.complete();
          }
        } on FirebaseAuthException catch (e) {
          if (!completer.isCompleted) completer.completeError(e);
        } catch (e) {
          if (!completer.isCompleted) completer.completeError(e);
        }
      },
      codeAutoRetrievalTimeout: (verificationId) {
        if (!completer.isCompleted) {
          completer.completeError(
            FirebaseAuthException(
              code: 'timeout',
              message: 'Timed out waiting for SMS code.',
            ),
          );
        }
      },
      timeout: const Duration(minutes: 2),
    );

    await completer.future;
    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
  }

  Future<String?> _promptForSmsCode(String phoneNumber) async {
    final controller = TextEditingController();
    String? errorText;
    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (ctx, setState) {
              return AlertDialog(
                title: const Text('Verify your phone'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Enter the 6-digit code sent to $phoneNumber.'),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: InputDecoration(
                        labelText: 'SMS code',
                        counterText: '',
                        errorText: errorText,
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(null),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () {
                      final value = controller.text.trim();
                      if (value.length != 6) {
                        setState(() {
                          errorText = 'Enter the 6-digit code.';
                        });
                        return;
                      }
                      Navigator.of(ctx).pop(value);
                    },
                    child: const Text('Verify'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      controller.dispose();
    }
  }

  // ---- ID GENERATION ----
  // Driver IDs: 00####   Relative IDs: 01####
  void _generateIdForCurrentRole() {
    final rand = Random.secure();

    String gen() {
      final prefix = (_userType == UserType.driver) ? '00' : '01';
      final number = rand.nextInt(10000); // 0..9999
      final four = number.toString().padLeft(4, '0');
      return '$prefix$four'; // total length = 6
    }

    String candidate = gen();
    // Ensure we don't re-issue within this session
    while (_issuedIds.contains(candidate)) {
      candidate = gen();
    }
    _issuedIds.add(candidate);
    _idNumber.text = candidate;
    setState(() {}); // update UI if needed
  }

  // ---- VALIDATORS ----
  String? _validateName(String? v) {
    if (v == null || v.trim().isEmpty) return 'Name is required';
    return null;
  }

  String? _validateEmail(String? v) {
    if (v == null || v.trim().isEmpty) return 'Email is required';
    final ok = RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(v.trim());
    return ok ? null : 'Enter a valid email';
  }

  String? _validateGeneratedId(String? v) {
    if (v == null || v.trim().isEmpty) return 'ID Number is required';
    final s = v.trim();
    if (_userType == UserType.driver) {
      if (!RegExp(r'^00\d{4}$').hasMatch(s)) {
        return 'Driver ID must be 6 digits starting with 00';
      }
    } else {
      if (!RegExp(r'^01\d{4}$').hasMatch(s)) {
        return 'Relative ID must be 6 digits starting with 01';
      }
    }
    return null;
  }

  String? _validateDriverRef(String? v) {
    if (_userType == UserType.relative) {
      // Required: relatives must provide their driver's ID at signup
      if (v == null || v.trim().isEmpty) return "Driver's ID is required";
      final trimmed = v.trim();
      if (!RegExp(r'^00\d{4}$').hasMatch(trimmed)) {
        return 'Driver\'s ID must be 6 digits starting with 00';
      }
      if (trimmed == _idNumber.text.trim()) {
        return 'Your ID cannot be the same as the driver\'s ID';
      }
      // (Optional existence check could be added here.)
    }
    return null;
  }

  String? _validateMobile(String? v) {
    if (v == null || v.trim().isEmpty) return 'Mobile number is required';
    final s = v.replaceAll(' ', '');
    // Rules:
    // - Local format: exactly 11 digits (e.g., 0917xxxxxxx)
    // - International PH: exactly 13 characters starting with +63 (e.g., +63917xxxxxxx)
    if (s.startsWith('+')) {
      if (!s.startsWith('+63')) {
        return 'Use +63 for international format (e.g., +63917xxxxxxx)';
      }
      if (s.length < 13) {
        return 'Number is too short. Must be 13 characters with +63';
      }
      if (s.length > 13) {
        return 'Number is too long. Must be 13 characters with +63';
      }
      if (!RegExp(r'^\+63\d{10} ?$'.replaceAll('\u0000', '')).hasMatch(s)) {
        return 'After +63, enter exactly 10 digits (e.g., +63917xxxxxxx)';
      }
    } else {
      if (!RegExp(r'^\d{11}$').hasMatch(s)) {
        if (s.length < 11) {
          return 'Number is too short. Enter exactly 11 digits';
        }
        if (s.length > 11) return 'Number is too long. Enter exactly 11 digits';
        return 'Enter digits only (e.g., 0917xxxxxxx)';
      }
    }
    return null;
  }

  String? _validatePassword(String? v) {
    if (v == null || v.isEmpty) return 'Password is required';
    if (v.length < 6) return 'Minimum 6 characters';
    return null;
  }

  String? _validateConfirm(String? v) {
    if (v != _password.text) return 'Passwords do not match';
    return null;
  }

  // ---- REGISTER (backend) ----
  Future<void> _register() async {
    if (!_agree) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please accept the Terms')));
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final messenger = ScaffoldMessenger.of(context);

    try {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(content: Text('Creating account…')),
      );

      final cred = await authServices.value.createAccount(
        email: _email.text.trim(),
        password: _password.text,
      );
      await authServices.value.updateUsername(newusername: _name.text.trim());

      final rawMobile = _mobile.text.trim();
      final normalizedMobile = _normalizePhoneForAuth(rawMobile);

      if (cred.user != null && !kDisablePhoneVerification) {
        try {
          if (kDebugMode) {
            debugPrint('[SignUp] Verifying phone number…');
          }
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(content: Text('Verifying phone number…')),
            );
          await _ensurePhoneNumberLinked(cred.user!, normalizedMobile);
        } on FirebaseAuthException catch (phoneError) {
          try {
            await cred.user?.delete();
          } catch (_) {}
          await authServices.value.signOut();
          if (!mounted) return;
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Could not verify your phone number: ${_friendlyPhoneLinkError(phoneError)}',
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
          return;
        } catch (phoneError) {
          try {
            await cred.user?.delete();
          } catch (_) {}
          await authServices.value.signOut();
          if (!mounted) return;
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Could not verify your phone number: ${_friendlySignUpError(phoneError)}',
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
          return;
        }
      } else if (cred.user != null && kDisablePhoneVerification) {
        if (kDebugMode) {
          debugPrint('[SignUp] Phone verification disabled – not verifying');
        }
      }

      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Saving your profile…')));

      final uid = cred.user?.uid;
      if (uid != null) {
        try {
          await DbService.instance.saveUserProfile(
            uid: uid,
            name: _name.text.trim(),
            email: _email.text.trim(),
            userType: _userType == UserType.driver ? 'driver' : 'relative',
            idNumber: _idNumber.text.trim(),
            driverIdRef:
                _userType == UserType.relative &&
                    _driverIdRef.text.trim().isNotEmpty
                ? _driverIdRef.text.trim()
                : null,
            mobile: rawMobile,
            mobileE164: normalizedMobile,
          );
        } on FirebaseException catch (fe) {
          try {
            await cred.user?.delete();
          } catch (_) {}
          await authServices.value.signOut();
          if (!mounted) return;
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Could not save your profile: ${_friendlySignUpError(fe)}',
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
          return; // stop flow here
        }
      }

      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Account created'),
          content: Text(
            'Your ID Number is ${_idNumber.text.trim()}.'
            '\nUse this ID and your password to sign in.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      Navigator.pop(context); // back to Sign In
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      if (e.code == 'email-already-in-use') {
        await showDialog<void>(
          context: context,
          builder: (ctx) {
            return AlertDialog(
              title: const Text('Email already in use'),
              content: Text(
                'An account already exists for ${_email.text.trim()}.'
                '\nPlease use Sign In to access your account.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.pop(context); // back to Sign In
                  },
                  child: const Text('Go to Sign In'),
                ),
              ],
            );
          },
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Sign up failed: ${_friendlySignUpError(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } on Exception catch (e) {
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Sign up failed: ${_friendlySignUpError(e)}'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _promptAgreement() async {
    final accepted = await _showAgreements(requireAcceptance: true);
    if (!mounted) return;
    setState(() => _agree = accepted);
  }

  Future<bool> _showAgreements({bool requireAcceptance = false}) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Terms & Privacy Policy'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'By creating an account you acknowledge and accept the following:',
                ),
                SizedBox(height: 12),
                Text(
                  '• We collect the information you provide (name, email, role, phone number, and ID numbers) to operate the AutoAlert service and deliver fatigue alerts.',
                ),
                SizedBox(height: 8),
                Text(
                  '• Your data may be shared with trusted service providers (e.g. Firebase) solely to run core features such as authentication, notifications, and data storage.',
                ),
                SizedBox(height: 8),
                Text(
                  '• You are responsible for keeping your login credentials secure and for the accuracy of the information you submit.',
                ),
                SizedBox(height: 8),
                Text(
                  '• You may request deletion of your account at any time from the profile screen; deleting an account permanently removes associated fatigue logs and alerts.',
                ),
                SizedBox(height: 8),
                Text(
                  '• Continued use of the app constitutes acceptance of future updates to these terms. We will notify you of material changes where required.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(requireAcceptance ? 'Cancel' : 'Close'),
          ),
          if (requireAcceptance)
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('I Agree'),
            ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    const spacing = SizedBox(height: 14);

    return Scaffold(
      appBar: AppBar(title: const Text('Sign Up')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: ListView(
                  children: [
                    Text(
                      'Create your account',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 16),

                    // Full name
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                      validator: _validateName,
                    ),
                    spacing,

                    // Email
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: _validateEmail,
                    ),
                    spacing,

                    // User type (Driver / Relative)
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'User type',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<UserType>(
                          value: _userType,
                          items: const [
                            DropdownMenuItem(
                              value: UserType.driver,
                              child: Text('Driver'),
                            ),
                            DropdownMenuItem(
                              value: UserType.relative,
                              child: Text('Relative'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val == null) return;
                            setState(() {
                              _userType = val;
                              _driverIdRef.clear();
                              _generateIdForCurrentRole();
                            });
                          },
                        ),
                      ),
                    ),
                    spacing,

                    // Auto-generated ID Number (read-only)
                    TextFormField(
                      controller: _idNumber,
                      readOnly: true,
                      decoration: InputDecoration(
                        labelText: 'Your ID Number (auto-generated)',
                        prefixIcon: const Icon(
                          Icons.confirmation_number_outlined,
                        ),
                        suffixIcon: IconButton(
                          tooltip: 'Regenerate',
                          onPressed: _generateIdForCurrentRole,
                          icon: const Icon(Icons.refresh),
                        ),
                      ),
                      validator: _validateGeneratedId,
                    ),
                    spacing,

                    // Driver's ID Number (only for relatives)
                    if (_userType == UserType.relative) ...[
                      TextFormField(
                        controller: _driverIdRef,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Driver\'s ID Number',
                          hintText: 'e.g., 00xxxx',
                          helperText:
                              'Ask your driver for their 6-digit ID starting with 00.',
                          prefixIcon: Icon(Icons.link),
                        ),
                        validator: _validateDriverRef,
                      ),
                      spacing,
                    ],

                    // Mobile number
                    TextFormField(
                      controller: _mobile,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Mobile number',
                        hintText: 'e.g., 0917xxxxxxx or +63917xxxxxxx',
                        prefixIcon: Icon(Icons.phone_android),
                      ),
                      validator: _validateMobile,
                    ),
                    spacing,

                    // Password
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure1,
                      decoration: InputDecoration(
                        labelText: 'Password (min 6)',
                        helperText: 'Use at least 6 characters',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _obscure1 = !_obscure1),
                          icon: Icon(
                            _obscure1 ? Icons.visibility_off : Icons.visibility,
                          ),
                        ),
                      ),
                      validator: _validatePassword,
                    ),
                    spacing,

                    // Confirm password
                    TextFormField(
                      controller: _confirm,
                      obscureText: _obscure2,
                      decoration: InputDecoration(
                        labelText: 'Confirm password',
                        prefixIcon: const Icon(Icons.lock_reset),
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _obscure2 = !_obscure2),
                          icon: Icon(
                            _obscure2 ? Icons.visibility_off : Icons.visibility,
                          ),
                        ),
                      ),
                      validator: _validateConfirm,
                    ),

                    Align(
                      alignment: Alignment.centerLeft,
                      child: InkWell(
                        onTap: _promptAgreement,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _agree
                                    ? Icons.check_box
                                    : Icons.check_box_outline_blank,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'I agree to the Terms & Privacy Policy',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      decoration: TextDecoration.underline,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 8),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _register,
                        child: const Text('Create account'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Already have an account? Sign in'),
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
