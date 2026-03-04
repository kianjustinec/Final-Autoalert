import 'package:flutter/material.dart';
import '../backend/auth_services.dart';
import '../backend/drive_mode.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _driveModeActive = false;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;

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
              leading: const Icon(Icons.settings),
              title: const Text('Settings'),
              onTap: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.pushNamed('/settings');
              },
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Profile'),
              onTap: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.pushNamed('/profile');
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('About'),
              onTap: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.pushNamed('/about');
              },
            ),
            ListTile(
              leading: const Icon(Icons.list_alt),
              title: const Text('Fatigue Log'),
              onTap: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.pushNamed('/fatigue-log');
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Sign Out'),
              onTap: () async {
                final nav = Navigator.of(context);
                nav.pop(); // close drawer
                try {
                  await authServices.value.signOut();
                } catch (_) {}
                // Use captured NavigatorState to avoid using context after await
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
          style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.5),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            color: Colors.white.withValues(alpha: 0.25),
          ),
        ),
      ),

      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: Icon(
                    _driveModeActive ? Icons.car_crash : Icons.directions_car,
                  ),
                  onPressed: () {
                    setState(() {
                      _driveModeActive = !_driveModeActive; // toggle
                      if (_driveModeActive) {
                        DriveModeService.instance.start();
                      } else {
                        DriveModeService.instance.stop();
                      }
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _driveModeActive
                        ? Colors
                              .green // active = green
                        : const Color(0xFFBDBDBD), // default = gray
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                    elevation: 0,
                  ),
                  label: Text(
                    _driveModeActive ? 'Drive Mode ON' : 'Drive Mode',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (_driveModeActive)
                Card(
                  color: Colors.white.withValues(alpha: 0.06),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Recent fatigue events',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        _RecentEventsList(),
                        const SizedBox(height: 8),
                        const Text(
                          'Note: This is a simulator. Connect real sensors/camera to replace this logic.',
                          style: TextStyle(fontSize: 12, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentEventsList extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final uid = authServices.value.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();
    final stream = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('fatigueEvents')
        .orderBy('timestamp', descending: true)
        .limit(5)
        .snapshots();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator();
        }
        final docs = snap.data?.docs ?? const [];
        if (docs.isEmpty) return const Text('No events yet.');
        return Column(
          children: [
            for (final d in docs)
              ListTile(
                dense: true,
                leading: const Icon(Icons.warning_amber, color: Colors.amber),
                title: Text('${d.data()['type']}'),
                subtitle: Text(
                  '${(d.data()['timestamp'] as Timestamp).toDate()}',
                ),
                trailing: (d.data()['lat'] != null && d.data()['lng'] != null)
                    ? const Icon(
                        Icons.location_pin,
                        color: Colors.lightBlueAccent,
                      )
                    : null,
              ),
          ],
        );
      },
    );
  }
}
