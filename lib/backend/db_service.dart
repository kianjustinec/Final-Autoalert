import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart' as fc;

class DbService {
  DbService._();
  static final DbService instance = DbService._();

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Future<void> saveUserProfile({
    required String uid,
    required String name,
    required String email,
    required String userType, // 'driver' | 'relative'
    required String idNumber,
    String? driverIdRef,
    required String mobile,
    String? mobileE164,
  }) async {
    final usersRef = _db.collection('users').doc(uid);
    final data = <String, dynamic>{
      'name': name,
      'email': email,
      'userType': userType,
      'idNumber': idNumber,
      if (driverIdRef != null && driverIdRef.isNotEmpty)
        'driverIdRef': driverIdRef,
      'mobile': mobile,
      if (mobileE164 != null && mobileE164.isNotEmpty) 'mobileE164': mobileE164,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    // If a relative supplied driverIdRef, attempt to resolve the driver's auth uid to also store driverUidRef
    if (userType == 'relative' &&
        driverIdRef != null &&
        driverIdRef.isNotEmpty) {
      try {
        final driverUid = await getUidByIdNumber(driverIdRef);
        if (driverUid != null) {
          data['driverUidRef'] = driverUid;
        }
      } catch (_) {
        // ignore resolution failure; can be backfilled later
      }
    }
    await usersRef.set(data, SetOptions(merge: true));

    final idMapRef = _db.collection('ids').doc(idNumber);
    try {
      await _db.runTransaction((tx) async {
        final idSnap = await tx.get(idMapRef);
        if (idSnap.exists) {
          final existingUid = idSnap.data()?['uid'] as String?;
          if (existingUid != null && existingUid != uid) {
            throw Exception('ID number already in use. Please regenerate.');
          }
        }
        tx.set(idMapRef, {
          'uid': uid,
          'email': email, // cache email for id->email sign-in
          'updatedAt': FieldValue.serverTimestamp(),
          if (!idSnap.exists) 'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } on fc.FirebaseException catch (e) {
      // Ignore permission-denied for the ids mapping so profile creation can proceed.
      if (e.code != 'permission-denied') rethrow;
    }
  }

  /// Fetch a user profile document by its auth uid. Returns the raw map or null
  /// if the document does not exist or cannot be read (e.g., permission denied).
  Future<Map<String, dynamic>?> fetchUserByUid(String uid) async {
    try {
      final snap = await _db.collection('users').doc(uid).get();
      if (!snap.exists) return null;
      return snap.data();
    } on fc.FirebaseException {
      return null;
    }
  }

  /// Fetch a user profile by its 6-digit idNumber (00xxxx or 01xxxx). Uses a
  /// query on the users collection. Returns null if not found / not permitted.
  Future<Map<String, dynamic>?> fetchUserByIdNumber(String idNumber) async {
    try {
      final q = await _db
          .collection('users')
          .where('idNumber', isEqualTo: idNumber)
          .limit(1)
          .get();
      if (q.docs.isEmpty) return null;
      return q.docs.first.data();
    } on fc.FirebaseException {
      return null;
    }
  }

  /// Stream the relatives linked to a driver via driverIdRef == driverIdNumber.
  /// Emits an empty list if none or if permission denied (permission-denied is
  /// swallowed to keep UI simple).
  Stream<List<Map<String, dynamic>>> watchRelatives(String driverIdNumber) {
    return _db
        .collection('users')
        .where('driverIdRef', isEqualTo: driverIdNumber)
        .snapshots()
        .map((snap) => snap.docs.map((d) => d.data()).toList())
        .handleError((_) => <Map<String, dynamic>>[]);
  }

  /// Stream the driver profile for a relative given the relative's driverIdRef.
  /// If driverIdRef is null/empty, emits null immediately.
  Stream<Map<String, dynamic>?> watchDriverForRelative(String? driverIdRef) {
    if (driverIdRef == null || driverIdRef.isEmpty) {
      return Stream.value(null);
    }
    final query = _db
        .collection('users')
        .where('idNumber', isEqualTo: driverIdRef)
        .limit(1)
        .snapshots();
    return query.map(
      (snap) => snap.docs.isEmpty ? null : snap.docs.first.data(),
    );
  }

  Map<String, Object?> debugInfo() {
    final app = _db.app; // FirebaseApp
    return {
      'projectId': app.options.projectId,
      'appName': app.name,
      'databaseId': '(default)',
    };
  }

  /// Resolve a Firebase Auth uid from a 6-digit idNumber.
  Future<String?> getUidByIdNumber(String idNumber) async {
    try {
      // Primary: use the ids mapping for O(1) lookup
      final snap = await _db.collection('ids').doc(idNumber).get();
      if (snap.exists) {
        final mapped = (snap.data() ?? const {})['uid'] as String?;
        if (mapped != null && mapped.isNotEmpty) return mapped;
      }

      // Fallback: query users collection by idNumber in case the ids mapping
      // wasn't created (e.g., rules blocked it during sign-up)
      final q = await _db
          .collection('users')
          .where('idNumber', isEqualTo: idNumber)
          .limit(1)
          .get();
      if (q.docs.isEmpty) return null;
      return q.docs.first.id;
    } on fc.FirebaseException {
      // Permission-denied or other read errors: treat as not found for UI.
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Ensure the driver's document has an emergencyContactMobile field populated
  /// from a linked relative (the most recently created relative referencing this driver).
  /// This avoids needing relatives to write into the driver's doc (staying within rules
  /// that only allow the owner to modify their user document).
  Future<void> ensureDriverEmergencyContact(String driverUid) async {
    try {
      final driverRef = _db.collection('users').doc(driverUid);
      final driverSnap = await driverRef.get();
      if (!driverSnap.exists) return;
      final data = driverSnap.data() ?? {};
      if ((data['userType'] as String?) != 'driver') return; // only drivers
      final currentContact = (data['emergencyContactMobile'] as String?)
          ?.trim();
      final driverIdNumber = (data['idNumber'] as String?)?.trim();
      if (driverIdNumber == null || driverIdNumber.isEmpty) return;

      // Query relatives referencing this driver, most recent first
      final relativesQ = await _db
          .collection('users')
          .where('driverIdRef', isEqualTo: driverIdNumber)
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();
      if (relativesQ.docs.isEmpty) return; // none linked yet
      final relative = relativesQ.docs.first.data();
      final relativeMobile = (relative['mobile'] as String?)?.trim();
      if (relativeMobile == null || relativeMobile.isEmpty) return;
      if (currentContact == relativeMobile) return; // already up to date

      await driverRef.set({
        'emergencyContactMobile': relativeMobile,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // Silently ignore; this is a best-effort enrichment.
    }
  }
}
