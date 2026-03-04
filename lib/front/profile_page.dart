import 'dart:io';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../backend/auth_services.dart';
import '../backend/db_service.dart';
import '../backend/role_theme_scope.dart';

enum _PhotoChoice { gallery, avatar }

const List<String> _avatarAssets = [
  'assets/Project Pics/Boys/b1.jpg',
  'assets/Project Pics/Boys/b2.jpg',
  'assets/Project Pics/Boys/b3.jpg',
  'assets/Project Pics/Boys/b4.jpg',
  'assets/Project Pics/Girl/g1.jpg',
  'assets/Project Pics/Girl/g2.jpg',
  'assets/Project Pics/Girl/g3.jpg',
  'assets/Project Pics/Girl/g4.jpg',
];

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  // Controllers
  final _driverIdCtrl = TextEditingController();
  final _relativeIdCtrl = TextEditingController();
  final _editNameCtrl = TextEditingController();
  final _editMobileCtrl = TextEditingController();
  final _editEContactNameCtrl = TextEditingController();
  final _editEContactPhoneCtrl = TextEditingController();
  final _editLicenseCtrl = TextEditingController();
  final _editPlateCtrl = TextEditingController();
  final _editHomeBaseCtrl = TextEditingController();

  bool _isEditing = false;
  bool _isUploadingAvatar = false;

  @override
  void dispose() {
    _driverIdCtrl.dispose();
    _relativeIdCtrl.dispose();
    _editNameCtrl.dispose();
    _editMobileCtrl.dispose();
    _editEContactNameCtrl.dispose();
    _editEContactPhoneCtrl.dispose();
    _editLicenseCtrl.dispose();
    _editPlateCtrl.dispose();
    _editHomeBaseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RoleThemeScope(
      builder: (context, isDriver, themeMode) {
        final user = authServices.value.currentUser;
        final uid = user?.uid;
        final email = user?.email ?? 'No email';

        return Scaffold(
          appBar: AppBar(title: const Text('Profile')),
          body: uid == null
              ? const Center(child: Text('No user signed in'))
              : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .snapshots(),
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (!snap.hasData || !snap.data!.exists) {
                      return const Center(
                        child: Text('Profile not found in database.'),
                      );
                    }

                    final data = snap.data!.data() ?? const {};
                    final name =
                        (data['name'] as String?) ??
                        user?.displayName ??
                        'Unknown';
                    final userType = (data['userType'] as String?) ?? 'driver';
                    final idNumber = (data['idNumber'] as String?) ?? 'unknown';
                    final mobile = (data['mobile'] as String?) ?? '—';
                    final driverIdRef = data['driverIdRef'] as String?;
                    final photoUrl = data['photoUrl'] as String?;
                    final emergencyContactName =
                        (data['emergencyContactName'] as String?) ?? '—';
                    final emergencyContactPhone =
                        (data['emergencyContactPhone'] as String?) ?? '—';
                    final driverLicense =
                        (data['driverLicense'] as String?) ?? '—';
                    final vehiclePlate =
                        (data['vehiclePlate'] as String?) ?? '—';
                    final homeBase = (data['homeBase'] as String?) ?? '—';
                    final locationStatus =
                        (driverIdRef != null && driverIdRef.trim().isNotEmpty)
                        ? "Following your driver's shared route"
                        : 'Link a driver to begin receiving updates';

                    void enterEdit() {
                      _editNameCtrl.text = name;
                      _editMobileCtrl.text = mobile == '—' ? '' : mobile;
                      _editEContactNameCtrl.text = emergencyContactName == '—'
                          ? ''
                          : emergencyContactName;
                      _editEContactPhoneCtrl.text = emergencyContactPhone == '—'
                          ? ''
                          : emergencyContactPhone;
                      _editLicenseCtrl.text = driverLicense == '—'
                          ? ''
                          : driverLicense;
                      _editPlateCtrl.text = vehiclePlate == '—'
                          ? ''
                          : vehiclePlate;
                      _editHomeBaseCtrl.text = homeBase == '—' ? '' : homeBase;
                      setState(() => _isEditing = true);
                    }

                    Future<void> saveEdits() async {
                      final messenger = ScaffoldMessenger.of(context);
                      final newName = _editNameCtrl.text.trim();
                      final newMobile = _editMobileCtrl.text.trim();
                      final newEName = _editEContactNameCtrl.text.trim();
                      final newEPhone = _editEContactPhoneCtrl.text.trim();
                      final newLicense = _editLicenseCtrl.text.trim();
                      final newPlate = _editPlateCtrl.text.trim();
                      final newHomeBase = _editHomeBaseCtrl.text.trim();

                      if (newName.isEmpty) {
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Name is required')),
                        );
                        return;
                      }
                      if (newMobile.isEmpty) {
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Mobile is required')),
                        );
                        return;
                      }
                      final phoneOk = RegExp(
                        r'^(?:\+63\d{10}|0\d{10})$',
                      ).hasMatch(newMobile);
                      if (!phoneOk) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Enter a valid mobile: 11 digits or +63 followed by 10 digits',
                            ),
                          ),
                        );
                        return;
                      }
                      if (newEName.isNotEmpty && newEPhone.isEmpty) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Emergency contact phone is required when name is provided.',
                            ),
                          ),
                        );
                        return;
                      }
                      if (newEPhone.isNotEmpty) {
                        final eOk = RegExp(
                          r'^(?:\+63\d{10}|0\d{10})$',
                        ).hasMatch(newEPhone);
                        if (!eOk) {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Enter a valid emergency phone: 11 digits or +63 followed by 10 digits',
                              ),
                            ),
                          );
                          return;
                        }
                      }

                      try {
                        await FirebaseFirestore.instance
                            .collection('users')
                            .doc(uid)
                            .set({
                              'name': newName,
                              'mobile': newMobile,
                              if (newEName.isNotEmpty)
                                'emergencyContactName': newEName
                              else
                                'emergencyContactName': FieldValue.delete(),
                              if (newEPhone.isNotEmpty)
                                'emergencyContactPhone': newEPhone
                              else
                                'emergencyContactPhone': FieldValue.delete(),
                              if (newLicense.isNotEmpty)
                                'driverLicense': newLicense
                              else
                                'driverLicense': FieldValue.delete(),
                              if (newPlate.isNotEmpty)
                                'vehiclePlate': newPlate
                              else
                                'vehiclePlate': FieldValue.delete(),
                              if (newHomeBase.isNotEmpty)
                                'homeBase': newHomeBase
                              else
                                'homeBase': FieldValue.delete(),
                            }, SetOptions(merge: true));
                        setState(() => _isEditing = false);
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Profile updated')),
                        );
                      } catch (e) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Failed to update profile'),
                          ),
                        );
                      }
                    }

                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _headerCard(
                            context: context,
                            name: name,
                            email: email,
                            role: userType,
                            idNumber: idNumber,
                            onCopyId: () async {
                              await Clipboard.setData(
                                ClipboardData(text: idNumber),
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('ID copied')),
                              );
                            },
                            onEdit: enterEdit,
                            photoUrl: photoUrl,
                            isUploading: _isUploadingAvatar,
                            onChangePhoto: () =>
                                _changeProfilePhoto(context, uid),
                            isEditing: _isEditing,
                          ),
                          const SizedBox(height: 16),

                          if (_isEditing)
                            _sectionCard(
                              title: 'Edit profile',
                              icon: Icons.edit,
                              child: Column(
                                children: [
                                  TextField(
                                    controller: _editNameCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Name',
                                      filled: true,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _editMobileCtrl,
                                    keyboardType: TextInputType.phone,
                                    decoration: const InputDecoration(
                                      labelText: 'Mobile number',
                                      filled: true,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _editEContactNameCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Emergency contact name',
                                      filled: true,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _editEContactPhoneCtrl,
                                    keyboardType: TextInputType.phone,
                                    decoration: const InputDecoration(
                                      labelText: 'Emergency contact phone',
                                      filled: true,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  if (userType == 'driver') ...[
                                    TextField(
                                      controller: _editLicenseCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'Driver license',
                                        filled: true,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    TextField(
                                      controller: _editPlateCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'Vehicle plate',
                                        filled: true,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    TextField(
                                      controller: _editHomeBaseCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'Location',
                                        filled: true,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  Row(
                                    children: [
                                      FilledButton(
                                        onPressed: saveEdits,
                                        child: const Text('Save'),
                                      ),
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: () =>
                                            setState(() => _isEditing = false),
                                        child: const Text('Cancel'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            )
                          else if (userType == 'driver')
                            _driverContactCard(
                              uid: uid,
                              driverIdNumber: idNumber,
                              driverMobile: mobile,
                              fallbackName: emergencyContactName,
                              fallbackPhone: emergencyContactPhone,
                            )
                          else
                            _sectionCard(
                              title: 'Profile details',
                              icon: Icons.person_outline,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _kv('Mobile', mobile),
                                  const SizedBox(height: 8),
                                  _kv('Location', locationStatus),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Stay tuned for alerts in the feed when your linked driver triggers a fatigue event or critical update.',
                                  ),
                                ],
                              ),
                            ),

                          if (userType == 'driver') ...[
                            const SizedBox(height: 16),
                            _sectionCard(
                              title: 'Details',
                              icon: Icons.badge_outlined,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _kv('Driver License', driverLicense),
                                  const SizedBox(height: 8),
                                  _kv(
                                    'Location',
                                    homeBase == '—' ? 'Not set' : homeBase,
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),
                          if (userType == 'driver')
                            _sectionCard(
                              title: 'Export',
                              icon: Icons.ios_share,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FilledButton.icon(
                                  onPressed: () async {
                                    await _exportActivity(uid);
                                  },
                                  icon: const Icon(Icons.file_download),
                                  label: const Text('Export my activity (CSV)'),
                                ),
                              ),
                            )
                          else
                            _sectionCard(
                              title: 'Stay connected',
                              icon: Icons.notifications_active,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: const [
                                  Text(
                                    'You will receive notifications whenever your linked driver triggers a fatigue event or critical alert.',
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    'Make sure push notifications are enabled so you never miss an important update.',
                                  ),
                                ],
                              ),
                            ),

                          const SizedBox(height: 24),
                          ..._buildRoleSection(
                            context: context,
                            userType: userType,
                            idNumber: idNumber,
                            driverIdRef: driverIdRef,
                            uid: uid,
                          ),
                        ],
                      ),
                    );
                  },
                ),
        );
      },
    );
  }

  List<Widget> _buildRoleSection({
    required BuildContext context,
    required String userType,
    required String idNumber,
    required String? driverIdRef,
    required String uid,
  }) {
    if (userType == 'driver') {
      return [
        _sectionCard(
          title: 'Link a relative',
          icon: Icons.person_add_alt_1,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _relativeIdCtrl,
                  decoration: const InputDecoration(
                    labelText: "Relative's ID Number (01xxxx)",
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final rid = _relativeIdCtrl.text.trim();
                  if (!RegExp(r'^01\d{4}$').hasMatch(rid)) {
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Enter a valid Relative ID (01xxxx)'),
                      ),
                    );
                    return;
                  }
                  try {
                    final relUid = await DbService.instance.getUidByIdNumber(
                      rid,
                    );
                    if (relUid == null) {
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Relative not found')),
                      );
                      return;
                    }
                    await FirebaseFirestore.instance
                        .collection('users')
                        .doc(relUid)
                        .update({
                          'driverUidRef': uid,
                          'driverIdRef': idNumber,
                          'updatedAt': FieldValue.serverTimestamp(),
                        });
                    _relativeIdCtrl.clear();
                    if (!mounted) return;
                    messenger.showSnackBar(
                      const SnackBar(content: Text('Relative linked')),
                    );
                  } on FirebaseException catch (e) {
                    if (!mounted) return;
                    final msg = e.code == 'permission-denied'
                        ? 'This relative is already linked to another driver. Ask them to unlink first.'
                        : e.code == 'not-found'
                        ? 'Relative account not found.'
                        : 'Failed to link relative: ${e.message ?? e.code}';
                    messenger.showSnackBar(SnackBar(content: Text(msg)));
                  } catch (e) {
                    if (!mounted) return;
                    messenger.showSnackBar(
                      SnackBar(content: Text('Failed to link relative: $e')),
                    );
                  }
                },
                child: const Text('Link relative'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Your relatives', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const SizedBox(height: 8),
        // Combine relatives from driverIdRef and driverUidRef
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .where('driverIdRef', isEqualTo: idNumber)
              .snapshots(),
          builder: (context, byIdSnap) {
            final byIdDocs = (byIdSnap.data?.docs ?? const [])
                .where((d) => (d.data()['userType'] as String?) == 'relative')
                .toList();

            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .where('driverUidRef', isEqualTo: uid)
                  .where('userType', isEqualTo: 'relative')
                  .snapshots(),
              builder: (context, byUidSnap) {
                if (byIdSnap.connectionState == ConnectionState.waiting ||
                    byUidSnap.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(8),
                    child: LinearProgressIndicator(),
                  );
                }

                final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>>
                merged = {};
                for (final d in byIdDocs) {
                  merged[d.id] = d;
                }
                for (final d in (byUidSnap.data?.docs ?? const [])) {
                  merged[d.id] = d;
                }

                if (merged.isEmpty) {
                  return const Text('No relatives linked.');
                }

                final list = merged.values.toList()
                  ..sort(
                    (a, b) =>
                        (((a.data()['name'] as String?) ?? '').toLowerCase())
                            .compareTo(
                              ((b.data()['name'] as String?) ?? '')
                                  .toLowerCase(),
                            ),
                  );

                return Column(
                  children: [
                    for (final d in list) ...[
                      _personTile(
                        name: (d.data()['name'] as String?) ?? 'Unknown',
                        email: (d.data()['email'] as String?) ?? '—',
                        idNumber: (d.data()['idNumber'] as String?) ?? '—',
                        mobile: (d.data()['mobile'] as String?) ?? '—',
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                );
              },
            );
          },
        ),
      ];
    }

    // Relative
    return [
      Text('Your driver', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      if (driverIdRef == null || driverIdRef.isEmpty) ...[
        const Text('No driver linked.'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _driverIdCtrl,
                decoration: const InputDecoration(
                  labelText: "Driver's ID Number (00xxxx)",
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final did = _driverIdCtrl.text.trim();
                if (!RegExp(r'^00\d{4}$').hasMatch(did)) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Enter a valid Driver ID (00xxxx)'),
                    ),
                  );
                  return;
                }
                bool verified = true;
                String? driverUid;
                try {
                  driverUid = await DbService.instance.getUidByIdNumber(did);
                  if (driverUid == null) {
                    verified = false;
                  }
                } catch (_) {
                  verified = false;
                }
                try {
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .set({
                        'driverIdRef': did,
                        if (driverUid != null) 'driverUidRef': driverUid,
                        'updatedAt': FieldValue.serverTimestamp(),
                      }, SetOptions(merge: true));
                  _driverIdCtrl.clear();
                  if (!mounted) return;
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        verified
                            ? 'Driver linked'
                            : 'Driver ID saved. Could not verify the driver now.',
                      ),
                    ),
                  );
                  setState(() {});
                } catch (_) {
                  if (!mounted) return;
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Failed to link driver')),
                  );
                }
              },
              child: const Text('Link driver'),
            ),
          ],
        ),
      ] else ...[
        FutureBuilder<String?>(
          future: DbService.instance.getUidByIdNumber(driverIdRef),
          builder: (context, uidSnap) {
            if (uidSnap.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(8),
                child: LinearProgressIndicator(),
              );
            }
            if (uidSnap.hasError) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Unable to look up driver profile (permissions).',
                    style: TextStyle(color: Colors.orangeAccent),
                  ),
                  Text('Driver ID: $driverIdRef'),
                ],
              );
            }
            final driverUid = uidSnap.data;
            if (driverUid == null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Driver not found.'),
                  Text('Driver ID: $driverIdRef'),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: driverIdRef),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Driver ID copied')),
                        );
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy Driver ID'),
                    ),
                  ),
                ],
              );
            }
            return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              future: FirebaseFirestore.instance
                  .collection('users')
                  .doc(driverUid)
                  .get(),
              builder: (context, driverSnap) {
                if (driverSnap.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(8),
                    child: LinearProgressIndicator(),
                  );
                }
                if (!driverSnap.hasData || !driverSnap.data!.exists) {
                  return const Text('Driver profile missing.');
                }
                final d = driverSnap.data!.data() ?? const {};
                return _personTile(
                  name: (d['name'] as String?) ?? 'Unknown',
                  email: (d['email'] as String?) ?? '—',
                  idNumber: (d['idNumber'] as String?) ?? '—',
                  mobile: (d['mobile'] as String?) ?? '—',
                );
              },
            );
          },
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              try {
                await FirebaseFirestore.instance
                    .collection('users')
                    .doc(uid)
                    .update({
                      'driverIdRef': FieldValue.delete(),
                      'driverUidRef': FieldValue.delete(),
                      'updatedAt': FieldValue.serverTimestamp(),
                    });
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Driver unlinked')),
                );
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Failed to unlink driver: $e')),
                );
              }
            },
            icon: const Icon(Icons.link_off),
            label: const Text('Unlink driver'),
          ),
        ),
      ],
    ];
  }

  Widget _sectionCard({
    required String title,
    required Widget child,
    IconData? icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) Icon(icon, size: 18, color: Colors.white70),
            if (icon != null) const SizedBox(width: 6),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _glassCard(child: child),
      ],
    );
  }

  Future<void> _changeProfilePhoto(BuildContext context, String uid) async {
    if (_isUploadingAvatar) return;
    final choice = await showModalBottomSheet<_PhotoChoice>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(sheetContext).pop(_PhotoChoice.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Select an avatar'),
              onTap: () => Navigator.of(sheetContext).pop(_PhotoChoice.avatar),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (!context.mounted || choice == null) return;

    if (choice == _PhotoChoice.gallery) {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;
      if (!context.mounted) return;
      setState(() => _isUploadingAvatar = true);
      try {
        final fileBytes = await picked.readAsBytes();
        final ref = FirebaseStorage.instance
            .ref()
            .child('avatars')
            .child('$uid.jpg');
        await ref.putData(
          fileBytes,
          SettableMetadata(contentType: 'image/jpeg'),
        );
        final url = await ref.getDownloadURL();
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'photoUrl': url,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile photo updated')));
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to upload photo: $e')));
      } finally {
        if (mounted) {
          setState(() => _isUploadingAvatar = false);
        }
      }
      return;
    }

    if (choice == _PhotoChoice.avatar) {
      final selectedAsset = await _selectAvatar(context);
      if (selectedAsset == null) return;
      if (!context.mounted) return;
      setState(() => _isUploadingAvatar = true);
      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'photoUrl': 'asset:$selectedAsset',
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Avatar updated')));
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to update avatar: $e')));
      } finally {
        if (mounted) {
          setState(() => _isUploadingAvatar = false);
        }
      }
    }
  }

  Future<String?> _selectAvatar(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Choose an avatar',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 320,
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: _avatarAssets.length,
                  itemBuilder: (gridContext, index) {
                    final asset = _avatarAssets[index];
                    return InkWell(
                      onTap: () => Navigator.of(sheetContext).pop(asset),
                      borderRadius: BorderRadius.circular(16),
                      child: Ink(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          image: DecorationImage(
                            image: AssetImage(asset),
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _driverContactCard({
    required String uid,
    required String driverIdNumber,
    required String driverMobile,
    required String fallbackName,
    required String fallbackPhone,
  }) {
    final byIdStream = FirebaseFirestore.instance
        .collection('users')
        .where('driverIdRef', isEqualTo: driverIdNumber)
        .where('userType', isEqualTo: 'relative')
        .snapshots();
    final byUidStream = FirebaseFirestore.instance
        .collection('users')
        .where('driverUidRef', isEqualTo: uid)
        .where('userType', isEqualTo: 'relative')
        .snapshots();

    Widget buildCard({
      required String emergencyName,
      required String emergencyPhone,
      Widget? trailing,
    }) {
      return _sectionCard(
        title: 'Contact',
        icon: Icons.phone_android,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kv('Mobile', driverMobile),
            const SizedBox(height: 8),
            _kv('Emergency Contact', emergencyName),
            _kv('Emergency Phone', emergencyPhone),
            if (trailing != null) ...[const SizedBox(height: 8), trailing],
          ],
        ),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: byIdStream,
      builder: (context, byIdSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: byUidStream,
          builder: (context, byUidSnap) {
            if (byIdSnap.connectionState == ConnectionState.waiting ||
                byUidSnap.connectionState == ConnectionState.waiting) {
              return buildCard(
                emergencyName: fallbackName,
                emergencyPhone: fallbackPhone,
                trailing: const SizedBox(
                  height: 4,
                  child: LinearProgressIndicator(),
                ),
              );
            }

            final Map<String, QueryDocumentSnapshot<Map<String, dynamic>>>
            merged = {};
            for (final doc in byIdSnap.data?.docs ?? const []) {
              merged[doc.id] = doc;
            }
            for (final doc in byUidSnap.data?.docs ?? const []) {
              merged[doc.id] = doc;
            }

            if (merged.isEmpty) {
              return buildCard(
                emergencyName: 'No relative linked',
                emergencyPhone: '—',
                trailing: const Text(
                  'Link a relative so we can reach them in case of emergency.',
                ),
              );
            }

            final relatives = merged.values.toList()
              ..sort(
                (a, b) => (((a.data()['name'] as String?) ?? '').toLowerCase())
                    .compareTo(
                      ((b.data()['name'] as String?) ?? '').toLowerCase(),
                    ),
              );

            final first = relatives.first.data();
            final emergencyName = (first['name'] as String?) ?? fallbackName;
            final relPhone = (first['mobile'] as String?)?.trim();
            final emergencyPhone = (relPhone != null && relPhone.isNotEmpty)
                ? relPhone
                : fallbackPhone;

            return buildCard(
              emergencyName: emergencyName,
              emergencyPhone: emergencyPhone,
              trailing: relatives.length > 1
                  ? Text(
                      '${relatives.length} relatives linked – showing the first one.',
                    )
                  : null,
            );
          },
        );
      },
    );
  }

  Widget _glassCard({required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _personTile({
    required String name,
    required String email,
    required String idNumber,
    required String mobile,
  }) {
    return _glassCard(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person)),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(email),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _pill('ID: $idNumber', Icons.badge_outlined),
                  _pill('Mobile: $mobile', Icons.phone_iphone),
                ],
              ),
            ],
          ),
        ),
        isThreeLine: true,
      ),
    );
  }

  Widget _chip(String text, {IconData? icon, Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (color ?? Colors.white70).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) Icon(icon, size: 14, color: Colors.white70),
          if (icon != null) const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _pill(String text, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white70),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _headerCard({
    required BuildContext context,
    required String name,
    required String email,
    required String role,
    required String idNumber,
    required VoidCallback onCopyId,
    required VoidCallback onEdit,
    required String? photoUrl,
    required bool isUploading,
    required Future<void> Function() onChangePhoto,
    required bool isEditing,
  }) {
    final roleColor = role == 'driver' ? Colors.tealAccent : Colors.amberAccent;
    ImageProvider? avatarImage;
    if (photoUrl != null && photoUrl.isNotEmpty) {
      if (photoUrl.startsWith('asset:')) {
        avatarImage = AssetImage(photoUrl.substring(6));
      } else {
        avatarImage = NetworkImage(photoUrl);
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF102A68),
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        CircleAvatar(
                          radius: 32,
                          backgroundImage: avatarImage,
                          child: avatarImage == null
                              ? const Icon(Icons.person, size: 32)
                              : null,
                        ),
                        InkWell(
                          onTap: isUploading ? null : onChangePhoto,
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              isUploading
                                  ? Icons.hourglass_top
                                  : Icons.photo_camera,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            email,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: -8,
                            children: [
                              _chip(
                                role.toUpperCase(),
                                icon: Icons.verified_user,
                                color: roleColor,
                              ),
                              GestureDetector(
                                onTap: onCopyId,
                                child: _chip(
                                  'ID: $idNumber',
                                  icon: Icons.copy,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!isEditing)
                      IconButton(
                        tooltip: 'Edit profile',
                        onPressed: onEdit,
                        icon: const Icon(Icons.edit),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportActivity(String uid) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final base = FirebaseFirestore.instance.collection('users').doc(uid);
      final events = await base
          .collection('fatigueEvents')
          .orderBy('timestamp')
          .get();
      final critical = await base
          .collection('criticalAlerts')
          .orderBy('timestamp')
          .get();

      final buf = StringBuffer();
      buf.writeln('type,timestamp,lat,lng,message');
      for (final d in events.docs) {
        final m = d.data();
        final ts =
            (m['timestamp'] as Timestamp?)?.toDate().toIso8601String() ?? '';
        final lat = m['lat']?.toString() ?? '';
        final lng = m['lng']?.toString() ?? '';
        buf.writeln('event,$ts,$lat,$lng,');
      }
      for (final d in critical.docs) {
        final m = d.data();
        final ts =
            (m['timestamp'] as Timestamp?)?.toDate().toIso8601String() ?? '';
        final lat = m['lat']?.toString() ?? '';
        final lng = m['lng']?.toString() ?? '';
        final msg = (m['message'] as String?)?.replaceAll(',', ';') ?? '';
        buf.writeln('critical,$ts,$lat,$lng,$msg');
      }

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/autoalert_activity.csv');
      await file.writeAsString(buf.toString());
      await Share.shareXFiles([
        XFile(file.path),
      ], text: 'My AutoAlert activity');
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Failed to export activity')),
      );
    }
  }
}
