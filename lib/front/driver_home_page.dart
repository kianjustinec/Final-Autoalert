import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import '../backend/auth_services.dart';
import '../backend/drive_mode.dart';
import '../backend/feature_flags.dart';
import '../backend/theme_controller.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class DriverHomePage extends StatefulWidget {
  const DriverHomePage({super.key});

  @override
  State<DriverHomePage> createState() => _DriverHomePageState();
}

class _DriverHomePageState extends State<DriverHomePage> {
  bool _driveModeActive = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userDocSub;
  String? _lastOtpDevice;

  @override
  void initState() {
    super.initState();
    // If forced via flag, auto-start Drive Mode for simulation/demos
    if (kForceDriveModeOnStart) {
      _driveModeActive = true;
      // Delay to ensure widgets/bindings initialized
      WidgetsBinding.instance.addPostFrameCallback((_) {
        DriveModeService.instance.start();
        setState(() {});
      });
    } else {
      // On normal startup, sync the initial state from Firestore so that
      // the button reflects the user's persisted driveMode flag.
      _loadInitialDriveModeState();

      // Keep Drive Mode and device-link UI consistent with Firestore changes
      // (for example: Python logs out and forces driveMode=false).
      _subscribeToUserDoc();
    }

    // Listen for drive mode status messages and surface them as SnackBars.
    DriveModeService.instance.statusMessage.addListener(_onDriveStatusMessage);
  }

  void _subscribeToUserDoc() {
    _userDocSub?.cancel();
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) return;

    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
    _userDocSub = userRef.snapshots().listen(
      (snap) {
        final data = snap.data() ?? const {};
        final remoteDriveMode = data['driveMode'] == true;
        final otpDevice = (data['otp_device'] as String?)?.trim();

        // If a previously linked device disappears, it's usually a remote logout.
        final hadDevice = _lastOtpDevice != null && _lastOtpDevice!.isNotEmpty;
        final hasDevice = otpDevice != null && otpDevice.isNotEmpty;
        _lastOtpDevice = otpDevice;

        if (!mounted) return;

        if (_driveModeActive != remoteDriveMode) {
          setState(() {
            _driveModeActive = remoteDriveMode;
          });

          // Keep background DriveModeService consistent *without* writing back.
          if (remoteDriveMode && !DriveModeService.instance.isRunning) {
            DriveModeService.instance.start(writeFlag: false);
          } else if (!remoteDriveMode && DriveModeService.instance.isRunning) {
            DriveModeService.instance.stop(writeFlag: false);
          }
        }

        if (hadDevice && !hasDevice) {
          // If the link drops, ensure local Drive Mode is stopped immediately.
          if (_driveModeActive) {
            setState(() {
              _driveModeActive = false;
            });
          }
          if (DriveModeService.instance.isRunning) {
            DriveModeService.instance.stop(writeFlag: false);
          }

          // Optional: surface a hint to the user.
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Device disconnected.')),
          );
        }
      },
      onError: (_) {
        // Best-effort; UI can still be used manually.
      },
    );
  }

  Future<void> _loadInitialDriveModeState() async {
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) return;

    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = doc.data();
      final active = data != null && data['driveMode'] == true;
      if (!mounted) return;

      setState(() {
        _driveModeActive = active;
      });

      // Keep the background DriveModeService in sync with the stored flag.
      if (active && !DriveModeService.instance.isRunning) {
        DriveModeService.instance.start();
      } else if (!active && DriveModeService.instance.isRunning) {
        DriveModeService.instance.stop();
      }
    } catch (_) {
      // Best-effort only; if this fails, the user can still toggle manually.
    }
  }

  void _onDriveStatusMessage() {
    if (!mounted) return;
    final msg = DriveModeService.instance.statusMessage.value;
    if (msg == null || msg.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  @override
  void dispose() {
    DriveModeService.instance.statusMessage.removeListener(_onDriveStatusMessage);
    _userDocSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance.driverMode,
      builder: (context, mode, _) {
        final themedata = ThemeController.instance.themeForMode(mode);
        return Theme(
          data: themedata,
          child: Builder(
            builder: (ctx) {
              final bg = Theme.of(ctx).scaffoldBackgroundColor;

              return Scaffold(
                drawer: Drawer(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      const DrawerHeader(
                        decoration: BoxDecoration(color: Colors.indigo),
                        child: Text(
                          'Menu',
                          style: TextStyle(color: Colors.white, fontSize: 20),
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: const Text('Profile'),
                        onTap: () {
                          final nav = Navigator.of(ctx);
                          nav.pop();
                          nav.pushNamed('/profile');
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.settings),
                        title: const Text('Settings'),
                        onTap: () {
                          final nav = Navigator.of(ctx);
                          nav.pop();
                          nav.pushNamed('/settings');
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.list_alt),
                        title: const Text('Fatigue Log'),
                        onTap: () {
                          final nav = Navigator.of(ctx);
                          nav.pop();
                          nav.pushNamed('/fatigue-log');
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: const Text('About'),
                        onTap: () {
                          final nav = Navigator.of(ctx);
                          nav.pop();
                          nav.pushNamed('/about');
                        },
                      ),
                      _ConnectDeviceTile(ctx),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.logout, color: Colors.red),
                        title: const Text('Sign Out'),
                        onTap: () async {
                          final nav = Navigator.of(ctx);
                          nav.pop();
                          try {
                            await authServices.value.signOut();
                          } catch (_) {}
                          nav.pushNamedAndRemoveUntil('/', (r) => false);
                        },
                      ),
                    ],
                  ),
                ),
                appBar: AppBar(
                  backgroundColor: bg,
                  elevation: 0,
                  centerTitle: true,
                  title: const Text(
                    'AutoAlert',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  bottom: PreferredSize(
                    preferredSize: const Size.fromHeight(1),
                    child: Container(
                      height: 1,
                      color: Theme.of(
                        ctx,
                      ).colorScheme.onSurfaceVariant.withValues(alpha: 0.15),
                    ),
                  ),
                ),
                body: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _buildConnectionAwareHome(ctx),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildConnectionAwareHome(BuildContext ctx) {
    final screenSize = MediaQuery.of(ctx).size;
    final logoWidth = (screenSize.width * 0.62).clamp(180.0, 260.0);
    final logoHeight = (screenSize.height * 0.24).clamp(170.0, 250.0);
    final labelSize = (screenSize.width * 0.055).clamp(16.0, 22.0);
    // Increase upward offset for higher placement
    // Move a little lower
    final blockOffsetY = (screenSize.height * 0.11).clamp(33.0, 82.0);

    final uid = authServices.value.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();

    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: userRef.snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? const {};
        final otpDevice = (data['otp_device'] as String?)?.trim();
        final hasDevice = otpDevice != null && otpDevice.isNotEmpty;

        if (!hasDevice) {
          return _connectDeviceCard(
            ctx,
            subtitle: 'Connect your device to enable Drive Mode.',
          );
        }

        final otpRef =
            FirebaseFirestore.instance.collection('otps').doc(otpDevice);
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: otpRef.snapshots(),
          builder: (context, otpSnap) {
            final otpExists = otpSnap.data?.exists ?? false;
            final otpData = otpSnap.data?.data() ?? const {};
            final linkedUser = otpData['user_uuid'] as String?;
            final stillLinked = otpExists && linkedUser == uid;

            if (!stillLinked) {
              return _connectDeviceCard(
                ctx,
                subtitle: 'Previous link expired. Tap to reconnect.',
              );
            }

            // Device is connected. Show Drive Mode button + optional recent events.
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _driveModeActive
                    ? Semantics(
                        container: true,
                        label: 'Drive Mode On',
                        child: Transform.translate(
                          offset: Offset(0, -blockOffsetY),
                          child: Center(
                            child: Semantics(
                              button: true,
                              enabled: true,
                              label: 'Disable Drive Mode',
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: () => _handleDriveModeTap(ctx),
                                  customBorder: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: logoWidth,
                                          child: ClipRect(
                                            child: Align(
                                              alignment: Alignment.topCenter,
                                              widthFactor: 0.58,
                                              heightFactor: 0.76,
                                              child: Image.asset(
                                                'assets/2-removebg-preview.png',
                                                fit: BoxFit.contain,
                                                height: logoHeight,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'DRIVE MODE ON',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: labelSize,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 1.1,
                                            color: Theme.of(ctx)
                                                .colorScheme
                                                .onSurface,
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
                      )
                    : Semantics(
                        container: true,
                        label: 'Drive Mode Off',
                        child: Transform.translate(
                          offset: Offset(0, -blockOffsetY),
                          child: Center(
                            child: Semantics(
                              button: true,
                              enabled: true,
                              label: 'Enable Drive Mode',
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: () => _handleDriveModeTap(ctx),
                                  customBorder: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: logoWidth,
                                          child: ClipRect(
                                            child: Align(
                                              alignment: Alignment.topCenter,
                                              widthFactor: 0.58,
                                              heightFactor: 0.76,
                                              child: Image.asset(
                                                'assets/1-removebg-preview.png',
                                                fit: BoxFit.contain,
                                                height: logoHeight,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'DRIVE MODE OFF',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: labelSize,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 1.1,
                                            color: Theme.of(ctx)
                                                .colorScheme
                                                .onSurface,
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
                      ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _connectDeviceCard(BuildContext ctx, {required String subtitle}) {
    return Card(
      elevation: 0,
      color: Theme.of(ctx).colorScheme.surfaceContainerHigh.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.usb, size: 22),
                const SizedBox(width: 8),
                Text(
                  'Device connection',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Theme.of(ctx).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: TextStyle(
                color:
                    Theme.of(ctx).colorScheme.onSurface.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  await _showConnectDeviceDialog(ctx);
                },
                icon: const Icon(Icons.link),
                label: const Text('Connect Device'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleDriveModeTap(BuildContext context) async {
    // Simple toggle of drive mode; drowsiness is handled externally now.
    setState(() {
      _driveModeActive = !_driveModeActive;
      if (_driveModeActive) {
        DriveModeService.instance.start();
      } else {
        DriveModeService.instance.stop();
      }
    });
  }

  /// Drawer entry that shows either "Connect Device" or "Disconnect Device"
  /// depending on whether the current user's document has an `otp_device` field.
  Widget _ConnectDeviceTile(BuildContext ctx) {
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) {
      // If not signed in, show a disabled Connect Device entry.
      return const ListTile(
        leading: Icon(Icons.usb),
        title: Text('Connect Device'),
        subtitle: Text('Sign in first'),
        enabled: false,
      );
    }

    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: userRef.snapshots(),
      builder: (context, snapshot) {
        final nav = Navigator.of(ctx);
        if (!snapshot.hasData || !snapshot.data!.exists) {
          return ListTile(
            leading: const Icon(Icons.usb),
            title: const Text('Connect Device'),
            onTap: () async {
              nav.pop();
              await _showConnectDeviceDialog(ctx);
            },
          );
        }

        final data = snapshot.data!.data() ?? {};
        final otpDevice = (data['otp_device'] as String?)?.trim();
        final hasDevice = otpDevice != null && otpDevice.isNotEmpty;

        if (!hasDevice) {
          return ListTile(
            leading: const Icon(Icons.usb),
            title: const Text('Connect Device'),
            onTap: () async {
              nav.pop();
              await _showConnectDeviceDialog(ctx);
            },
          );
        }

        // If the user document claims a linked device, also verify that the
        // corresponding OTP document is still linked to this user. This avoids
        // showing a stale "Disconnect Device" UI when the OTP doc was
        // cleared or unlinked elsewhere (e.g., from the Raspberry Pi side or
        // via another client).
        final otpRef = FirebaseFirestore.instance.collection('otps').doc(otpDevice);
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: otpRef.snapshots(),
          builder: (context, otpSnap) {
            if (otpSnap.hasError) {
              // On errors, fall back to a conservative "Connect" state so
              // the user can always re-establish the link manually.
              return ListTile(
                leading: const Icon(Icons.usb),
                title: const Text('Connect Device'),
                onTap: () async {
                  nav.pop();
                  await _showConnectDeviceDialog(ctx);
                },
              );
            }

            final otpExists = otpSnap.data?.exists ?? false;
            final otpData = otpSnap.data?.data() ?? const {};
            final linkedUser = otpData['user_uuid'] as String?;
            final stillLinked = otpExists && linkedUser == uid;

            if (!stillLinked) {
              // The OTP document is missing or no longer linked to this user.
              // Treat this as disconnected and prompt the user to reconnect.
              return ListTile(
                leading: const Icon(Icons.usb),
                title: const Text('Connect Device'),
                subtitle: const Text('Previous link expired. Tap to reconnect.'),
                onTap: () async {
                  nav.pop();
                  await _showConnectDeviceDialog(ctx);
                },
              );
            }

            // Both the user doc and OTP doc agree that a device is linked.
            return ListTile(
              leading: const Icon(Icons.usb_off, color: Colors.redAccent),
              title: const Text('Disconnect Device'),
              subtitle: Text('Linked OTP: $otpDevice'),
              onTap: () async {
                nav.pop();
                await _disconnectDevice(ctx, otpDevice);
              },
            );
          },
        );
      },
    );
  }

  Future<void> _disconnectDevice(BuildContext context, String otp) async {
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No signed-in user to disconnect.')),
      );
      return;
    }
    try {
      final fs = FirebaseFirestore.instance;
      final userRef = fs.collection('users').doc(uid);

      // Remove otp_device from the user document.
      await userRef.set(
        {
          'otp_device': FieldValue.delete(),
          'driveMode': false,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      // Best-effort: clear user_uuid on the corresponding OTP doc so the
      // device is no longer logically linked.
      try {
        await fs.collection('otps').doc(otp).set(
          {
            'user_uuid': FieldValue.delete(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      } on FirebaseException catch (e) {
        // ignore: avoid_print
        print('DisconnectDevice otps error: code=${e.code} message=${e.message}');
      } catch (e) {
        // ignore: avoid_print
        print('DisconnectDevice otps error: $e');
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Device disconnected.')),
      );
    } on FirebaseException catch (e) {
      // Surface the exact reason so we can distinguish permission vs network.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to disconnect device (${e.code}).'),
        ),
      );
      // ignore: avoid_print
      print('DisconnectDevice user error: code=${e.code} message=${e.message}');
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to disconnect device.')),
      );
      // ignore: avoid_print
      print('DisconnectDevice error: $e');
    }
  }

  Future<void> _showConnectDeviceDialog(BuildContext context) async {
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You must be signed in to connect a device.')),
      );
      return;
    }

    await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        String? errorText;
        bool submitting = false;
        final controllers = List.generate(6, (_) => TextEditingController());
        final focusNodes = List.generate(6, (_) => FocusNode());
        final previousValues = List.filled(6, '');

        return StatefulBuilder(
          builder: (ctx, setState) {
            Future<void> submit() async {
              final otp = controllers.map((c) => c.text.trim()).join();
              if (otp.length != 6 || controllers.any((c) => c.text.trim().isEmpty)) {
                setState(() {
                  errorText = 'Enter all 6 digits.';
                });
                return;
              }
              setState(() {
                submitting = true;
                errorText = null;
              });
              try {
                final fs = FirebaseFirestore.instance;
                final ref = fs.collection('otps').doc(otp);
                final snap = await ref.get();
                if (!snap.exists) {
                  setState(() {
                    submitting = false;
                    errorText = 'Code not found. Check the number.';
                  });
                  return;
                }

                await ref.set({
                  'user_uuid': uid,
                  'linkedAt': FieldValue.serverTimestamp(),
                }, SetOptions(merge: true));

                // Also remember this OTP on the user's document so the UI
                // can reflect that a device is connected.
                await FirebaseFirestore.instance
                    .collection('users')
                    .doc(uid)
                    .set(
                  {
                    'otp_device': otp,
                    'updatedAt': FieldValue.serverTimestamp(),
                  },
                  SetOptions(merge: true),
                );

                if (Navigator.of(dialogCtx).canPop()) {
                  Navigator.of(dialogCtx).pop(true);
                }

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Device connected. You can start Drive Mode.')),
                );
              } on FirebaseException catch (e) {
                // Distinguish permission issues from connectivity.
                // ignore: avoid_print
                print('ConnectDevice Firestore error: code=${e.code} message=${e.message}');
                setState(() {
                  submitting = false;
                  errorText = 'Failed to connect (${e.code}). Please try again.';
                });
              } catch (e) {
                // ignore: avoid_print
                print('ConnectDevice error: $e');
                setState(() {
                  submitting = false;
                  errorText = 'Failed to connect. Please try again.';
                });
              }
            }

            return AlertDialog(
              title: const Text('Connect Device'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Enter the 6-digit code shown on the device display.',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(6, (index) {
                      return SizedBox(
                        width: 44,
                        height: 56,
                        child: TextField(
                          controller: controllers[index],
                          focusNode: focusNodes[index],
                          autofocus: index == 0,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 22),
                          keyboardType: TextInputType.number,
                          maxLength: 1,
                          decoration: const InputDecoration(
                            counterText: '',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(vertical: 8),
                            border: OutlineInputBorder(),
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(1),
                          ],
                          onChanged: (value) {
                            final previous = previousValues[index];
                            previousValues[index] = value;

                            // Typed a new digit into an empty box -> move forward.
                            if (previous.isEmpty && value.isNotEmpty) {
                              if (index < focusNodes.length - 1) {
                                focusNodes[index + 1].requestFocus();
                              } else {
                                focusNodes[index].unfocus();
                              }
                              return;
                            }

                            // Deleted the digit in this box (backspace) -> move back.
                            if (previous.isNotEmpty && value.isEmpty && index > 0) {
                              focusNodes[index - 1].requestFocus();
                            }
                          },
                        ),
                      );
                    }),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () {
                          Navigator.of(dialogCtx).pop(false);
                        },
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: submitting ? null : submit,
                  child: submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Connect'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

