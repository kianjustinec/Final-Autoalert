import 'package:flutter/material.dart';
// import 'password_reset_success.dart';
import '../backend/auth_services.dart';

/// Navigate here after sending the verification code from forgot_password.dart:
/// Navigator.of(context).push(MaterialPageRoute(
///   builder: (_) => ForgotPasswordChangePage(email: userEmail),
/// ));
class ForgotPasswordChangePage extends StatefulWidget {
  final String? email;

  const ForgotPasswordChangePage({super.key, this.email});

  @override
  State<ForgotPasswordChangePage> createState() =>
      _ForgotPasswordChangePageState();
}

class _ForgotPasswordChangePageState extends State<ForgotPasswordChangePage> {
  final _formKey = GlobalKey<FormState>();

  final _newPwdCtrl = TextEditingController();
  final _confirmPwdCtrl = TextEditingController();

  bool _showNew = false;
  bool _showConfirm = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _newPwdCtrl.dispose();
    _confirmPwdCtrl.dispose();
    super.dispose();
  }

  String? _validateNew(String? v) {
    final value = v ?? '';
    if (value.isEmpty) return 'New password is required';
    if (value.length < 8) return 'Use at least 8 characters';
    return null;
  }

  String? _validateConfirm(String? v) {
    if ((v ?? '').isEmpty) return 'Confirm your new password';
    if (v != _newPwdCtrl.text) return 'Passwords do not match';
    return null;
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);
    try {
      // Client-side update (requires user to have been recently authenticated)
      await authServices.value.updatePassword(newPassword: _newPwdCtrl.text);

      try {
        await authServices.value.signOut();
      } catch (_) {
        // Ignore sign-out failures; navigation will return user to the entry screen.
      }

      if (!mounted) return;
      // Go back to Sign In and clear navigation stack
      Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Set a new password')),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SingleChildScrollView(
              reverse: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Create a new password. Ensure it differs from previous ones for security',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _newPwdCtrl,
                        obscureText: !_showNew,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: 'NewPassword',
                          border: inputBorder,
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _showNew = !_showNew),
                            icon: Icon(
                              _showNew
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                          ),
                        ),
                        validator: _validateNew,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _confirmPwdCtrl,
                        obscureText: !_showConfirm,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _handleSubmit(),
                        decoration: InputDecoration(
                          labelText: 'Confirm Password',
                          border: inputBorder,
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _showConfirm = !_showConfirm),
                            icon: Icon(
                              _showConfirm
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                          ),
                        ),
                        validator: _validateConfirm,
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _isSubmitting ? null : _handleSubmit,
                          child: _isSubmitting
                              ? const SizedBox(
                                  height: 22,
                                  width: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Update Password'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
