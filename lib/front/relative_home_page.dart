import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../backend/auth_services.dart';
import '../backend/db_service.dart';
import '../backend/theme_controller.dart';

final Set<String> _driverUidCacheKeys = <String>{};

Future<void> _cacheDriverUidForRelative(String relativeUid, String driverUid) async {
  if (relativeUid.isEmpty || driverUid.isEmpty) return;
  final key = '$relativeUid|$driverUid';
  if (_driverUidCacheKeys.contains(key)) return;
  _driverUidCacheKeys.add(key);
  try {
    await FirebaseFirestore.instance.collection('users').doc(relativeUid).set({
      'driverUidRef': driverUid,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  } catch (_) {
    // Ignore failures; relative still operates off resolved UID in-memory.
  }
}

class RelativeHomePage extends StatelessWidget {
  const RelativeHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) {
      return const Scaffold(body: Center(child: Text('Not signed in')));
    }
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance.relativeMode,
      builder: (context, mode, _) {
        final theme = ThemeController.instance.themeForMode(mode);
        return Theme(
          data: theme,
          child: Builder(
            builder: (ctx) {
              final userDoc = FirebaseFirestore.instance
                  .collection('users')
                  .doc(uid);
              return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: userDoc.snapshots(),
                builder: (ctx, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Scaffold(
                      body: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final data = snap.data?.data() ?? const {};
                  final driverUidRef = (data['driverUidRef'] as String?)?.trim();
                  final driverIdRef = (data['driverIdRef'] as String?)?.trim();

                  return Scaffold(
                    appBar: AppBar(
                      title: const Text(
                        'AutoAlert',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 20,
                        ),
                      ),
                      centerTitle: true,
                    ),
                    drawer: Drawer(
                      child: ListView(
                        padding: EdgeInsets.zero,
                        children: [
                          const DrawerHeader(
                            decoration: BoxDecoration(color: Colors.indigo),
                            child: Text(
                              'Menu',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                              ),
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
                            leading: const Icon(Icons.info_outline),
                            title: const Text('About'),
                            onTap: () {
                              final nav = Navigator.of(ctx);
                              nav.pop();
                              nav.pushNamed('/about');
                            },
                          ),
                          const Divider(),
                          ListTile(
                            leading: const Icon(
                              Icons.logout,
                              color: Colors.red,
                            ),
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
                    body: LayoutBuilder(
                      builder: (context, constraints) {
                        final mapHeight = (constraints.maxHeight * 0.55)
                            .clamp(240.0, 520.0);
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.start,
                                children: [
                                  if (driverIdRef == null || driverIdRef.isEmpty) ...[
                                    const Text(
                                      'Go to Profile to link your driver and start receiving fatigue alerts.',
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton.icon(
                                      onPressed: () =>
                                          Navigator.of(ctx).pushNamed('/profile'),
                                      icon: const Icon(Icons.link),
                                      label: const Text('Link driver now'),
                                    ),
                                  ] else
                                    FutureBuilder<String?>(
                                      future: driverUidRef != null && driverUidRef.isNotEmpty
                                          ? Future.value(driverUidRef)
                                          : DbService.instance.getUidByIdNumber(driverIdRef),
                                      builder: (context, uidSnap) {
                                        if (uidSnap.connectionState ==
                                            ConnectionState.waiting) {
                                          return const Padding(
                                            padding: EdgeInsets.all(24),
                                            child: CircularProgressIndicator(),
                                          );
                                        }
                                        final resolvedUid = uidSnap.data;
                                        if (resolvedUid == null || resolvedUid.isEmpty) {
                                          return Column(
                                            children: [
                                              const Text(
                                                'Driver ID saved but the driver profile could not be located right now.',
                                                textAlign: TextAlign.center,
                                              ),
                                              const SizedBox(height: 12),
                                              Text('Driver ID: $driverIdRef'),
                                              const SizedBox(height: 16),
                                              FilledButton.icon(
                                                onPressed: () =>
                                                    Navigator.of(ctx).pushNamed('/profile'),
                                                icon: const Icon(Icons.manage_accounts),
                                                label: const Text('Review link in Profile'),
                                              ),
                                            ],
                                          );
                                        }

                                        if (driverUidRef == null ||
                                            driverUidRef.isEmpty) {
                                          Future.microtask(
                                            () => _cacheDriverUidForRelative(
                                              uid,
                                              resolvedUid,
                                            ),
                                          );
                                        }

                                        return Column(
                                          children: [
                                            _DriverLiveMap(
                                              driverUid: resolvedUid,
                                              height: mapHeight,
                                            ),
                                            const SizedBox(height: 16),
                                            _DriverSnapshotPanel(
                                              driverUid: resolvedUid,
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}

class _DriverSnapshotPanel extends StatelessWidget {
  final String driverUid;
  const _DriverSnapshotPanel({required this.driverUid});

  @override
  Widget build(BuildContext context) {
    final driverDoc = FirebaseFirestore.instance
        .collection('users')
        .doc(driverUid);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: driverDoc.snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        if (!snap.hasData || !snap.data!.exists) {
          return Card(
            margin: EdgeInsets.zero,
            color: Theme.of(
              context,
            ).colorScheme.errorContainer.withValues(alpha: 0.35),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Driver details unavailable',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Your linked driver could not be found. Ask them to double-check the link from their profile.',
                  ),
                ],
              ),
            ),
          );
        }

        final data = snap.data!.data() ?? const {};
        final name = (data['name'] as String?) ?? 'Driver';
        final mobile = (data['mobile'] as String?) ?? '—';
        final vehicle = (data['vehiclePlate'] as String?) ?? '—';
        final homeBase = (data['homeBase'] as String?) ?? '—';
        final bool isDriveModeOn = (data['driveMode'] as bool?) ?? false;
        final scheme = Theme.of(context).colorScheme;

        return Card(
          margin: EdgeInsets.zero,
          color: scheme.surfaceContainerHigh.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.drive_eta, color: Colors.lightBlueAccent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _infoRow(context, Icons.call, 'Driver phone', mobile),
                const SizedBox(height: 8),
                _infoRow(
                  context,
                  Icons.directions_car_filled,
                  'Drive mode',
                  isDriveModeOn ? 'Active' : 'Inactive',
                ),
                const SizedBox(height: 8),
                // _infoRow(
                //   context,
                //   Icons.directions_car_filled,
                //   'Vehicle plate',
                //   vehicle,
                // ),
                // const SizedBox(height: 8),
                // _infoRow(context, Icons.place_outlined, 'Home base', homeBase),
                // const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () =>
                      Navigator.of(context).pushNamed(
                        '/fatigue-log',
                        arguments: driverUid,
                      ),
                  icon: const Icon(Icons.warning_amber_rounded),
                  label: const Text('Recent alerts'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _infoRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 16, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DriverLiveMap extends StatelessWidget {
  final String driverUid;
  final double height;
  const _DriverLiveMap({required this.driverUid, required this.height});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final liveDoc = FirebaseFirestore.instance
        .collection('users')
        .doc(driverUid)
        .collection('status')
        .doc('live')
        .snapshots();
    final lastEvent = FirebaseFirestore.instance
        .collection('users')
        .doc(driverUid)
        .collection('fatigueEvents')
        .orderBy('timestamp', descending: true)
        .limit(1)
        .snapshots();

    return Card(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerHigh.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: liveDoc,
            builder: (context, liveSnap) {
              Map<String, dynamic>? liveData = liveSnap.data?.data();
              if (liveData != null &&
                  liveData['lat'] != null &&
                  liveData['lng'] != null) {
                final parsedLat = (liveData['lat'] as num).toDouble();
                final parsedLng = (liveData['lng'] as num).toDouble();
                // ignore: avoid_print
                print('[Map] Parsed liveData location: lat=$parsedLat, lng=$parsedLng');
                return _MapView(
                  lat: parsedLat,
                  lng: parsedLng,
                );
              }
              return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: lastEvent,
                builder: (context, evtSnap) {
                  final docs = (evtSnap.data?.docs ?? const [])
                      .map((d) => d.data())
                      .where((m) => m['lat'] != null && m['lng'] != null)
                      .cast<Map<String, dynamic>>()
                      .toList();
                  if (docs.isEmpty) {
                    // Always show a map even if no data exists.
                    // Default to National University Manila coordinates.
                    return _MapView(lat: 14.6067, lng: 120.9893);
                  }
                  final doc = docs.first;
                  final parsedLat = (doc['lat'] as num).toDouble();
                  final parsedLng = (doc['lng'] as num).toDouble();
                  // ignore: avoid_print
                  print('[Map] Parsed eventDoc location: lat=$parsedLat, lng=$parsedLng');
                  return _MapView(
                    lat: parsedLat,
                    lng: parsedLng,
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MapView extends StatelessWidget {
  final double lat;
  final double lng;
  const _MapView({required this.lat, required this.lng});

  @override
  Widget build(BuildContext context) {
    final center = LatLng(lat, lng);
    return FlutterMap(
      options: MapOptions(
        initialCenter: center,
        initialZoom: 14,
        interactionOptions: const InteractionOptions(
          // Disable rotation for a simpler UX.
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png',
          subdomains: const ['a', 'b', 'c'],
          userAgentPackageName: 'newautoalert',
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: center,
              width: 40,
              height: 40,
              child: const Icon(
                Icons.location_pin,
                color: Colors.red,
                size: 36,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// Removed banner that showed linked driver ID
