import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../backend/auth_services.dart';
import '../backend/role_theme_scope.dart';

class FatigueLogPage extends StatelessWidget {
  /// If [driverUid] is provided, show that driver's logs. Otherwise,
  /// default to the currently signed-in user's logs.
  final String? driverUid;

  const FatigueLogPage({super.key, this.driverUid});

  @override
  Widget build(BuildContext context) {
    return RoleThemeScope(
      builder: (ctx, isDriver, mode) {
        // Use explicit driverUid if provided (for relatives viewing driver logs),
        // otherwise fall back to the currently signed-in user's uid.
        final effectiveUid = driverUid ?? authServices.value.currentUser?.uid;
        if (effectiveUid == null) {
          return const Scaffold(body: Center(child: Text('No user signed in')));
        }

        final eventsStream = FirebaseFirestore.instance
          .collection('users')
          .doc(effectiveUid)
          .collection('fatigue_logs')
          .orderBy('timestamp', descending: true)
          .snapshots();
        final criticalStream = FirebaseFirestore.instance
          .collection('users')
          .doc(effectiveUid)
          .collection('critical_alert_logs')
          .orderBy('timestamp', descending: true)
          .snapshots();

        return Scaffold(
          appBar: AppBar(title: const Text('Fatigue Log')),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const Text(
                'Critical Alerts',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: criticalStream,
                builder: (context, snap) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (snap.hasError) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Critical logs error: ${snap.error}')),
                      );
                    } else if (snap.data != null) {
                      final docs = snap.data?.docs ?? const [];
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Loaded ${docs.length} critical logs')),
                      );
                    }
                  });
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const LinearProgressIndicator();
                  }
                  final docs = snap.data?.docs ?? const [];
                  if (docs.isEmpty) return const Text('No critical alerts.');
                  return Column(
                    children: [
                      for (final d in docs)
                        Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.notification_important,
                              color: Colors.redAccent,
                            ),
                            title: Text(
                              d.data()['reason'] ?? d.data()['message'] ?? 'Critical event',
                            ),
                            subtitle: Text(
                              '${(d.data()['timestamp'] as Timestamp).toDate()}',
                            ),
                            trailing:
                                (d.data()['lat'] != null &&
                                    d.data()['lng'] != null)
                                ? const Icon(Icons.location_on_outlined)
                                : null,
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'Fatigue Events',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: eventsStream,
                builder: (context, snap) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (snap.hasError) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Fatigue logs error: ${snap.error}')),
                      );
                    } else if (snap.data != null) {
                      final docs = snap.data?.docs ?? const [];
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Loaded ${docs.length} fatigue logs')),
                      );
                    }
                  });
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const LinearProgressIndicator();
                  }
                  final docs = snap.data?.docs ?? const [];
                  if (docs.isEmpty) return const Text('No events.');
                  return Column(
                    children: [
                      for (final d in docs)
                        Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.warning_amber,
                              color: Colors.amber,
                            ),
                            title: Text(
                              'Fatigue event',
                            ),
                            subtitle: Text(
                              '${(d.data()['timestamp'] as Timestamp).toDate()}',
                            ),
                            trailing:
                                (d.data()['lat'] != null &&
                                    d.data()['lng'] != null)
                                ? const Icon(Icons.location_pin)
                                : null,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
