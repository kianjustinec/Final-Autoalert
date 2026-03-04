import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'db_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

ValueNotifier<AuthServices> authServices = ValueNotifier(AuthServices());

class AuthServices {
  final FirebaseAuth firebaseAuth = FirebaseAuth.instance;

  User? get currentUser => firebaseAuth.currentUser;

  Stream<User?> get authStateChanges => firebaseAuth.authStateChanges();

  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    return await firebaseAuth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  /// Sign in using a 6-digit ID number instead of email.
  /// Flow: resolve uid from idNumber -> fetch user doc -> read stored email -> standard sign-in.
  Future<UserCredential> signInWithIdNumber({
    required String idNumber,
    required String password,
  }) async {
    // Resolve uid
    final trimmed = idNumber.trim();
    final firestore = FirebaseFirestore.instance;
    // Fast path: ids mapping
    String? email;
    String? uid;
    bool permissionDenied = false;
    if (kDebugMode) print('[ID LOGIN] start id=$trimmed');
    try {
      final idSnap = await firestore.collection('ids').doc(trimmed).get();
      if (idSnap.exists) {
        final data = idSnap.data() ?? const {};
        uid = data['uid'] as String?;
        email = (data['email'] as String?)?.trim();
        if (kDebugMode) {
          print('[ID LOGIN] ids mapping found uid=$uid email=$email');
        }
      } else {
        if (kDebugMode) print('[ID LOGIN] ids mapping NOT found');
      }
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        permissionDenied = true;
        if (kDebugMode) print('[ID LOGIN] permission-denied on ids/$trimmed');
      }
    } catch (_) {}
    uid ??= await DbService.instance.getUidByIdNumber(trimmed);
    if (kDebugMode) print('[ID LOGIN] after fallback uid=$uid email=$email');
    if (uid == null) {
      if (kDebugMode) print('[ID LOGIN] NO UID RESOLVED -> user-not-found');
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No account matches that ID number.',
      );
    }
    if (email == null || email.isEmpty) {
      // Fallback: fetch user profile to obtain email
      try {
        final snap = await firestore.collection('users').doc(uid).get();
        email = (snap.data() ?? const {})['email'] as String?;
        if (kDebugMode) print('[ID LOGIN] user doc fetched email=$email');
        // Attempt backfill of ids mapping (self-heal)
        if (email != null && email.isNotEmpty) {
          try {
            await firestore.collection('ids').doc(trimmed).set({
              'uid': uid,
              'email': email,
              'updatedAt': FieldValue.serverTimestamp(),
              'createdAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            if (kDebugMode) print('[ID LOGIN] backfilled ids/$trimmed');
          } on FirebaseException catch (e) {
            if (e.code == 'permission-denied') {
              permissionDenied = true;
              if (kDebugMode) print('[ID LOGIN] permission-denied on backfill');
            }
          }
        }
      } on FirebaseException catch (e) {
        if (e.code == 'permission-denied') permissionDenied = true;
        if (kDebugMode) print('[ID LOGIN] permission-denied fetching user doc');
      }
    }
    if (email == null || email.isEmpty) {
      if (permissionDenied) {
        if (kDebugMode) {
          print('[ID LOGIN] failing due to permission-denied without email');
        }
        throw FirebaseAuthException(
          code: 'permission-denied',
          message:
              'Cannot read account data (permission denied). Contact support.',
        );
      } else {
        if (kDebugMode) {
          print('[ID LOGIN] failing due to missing email after uid resolve');
        }
        throw FirebaseAuthException(
          code: 'invalid-user-data',
          message: 'Account missing email for sign-in.',
        );
      }
    }
    if (kDebugMode) print('[ID LOGIN] proceeding with email=$email');
    return signIn(email: email, password: password);
  }

  /// Wrapper that signs in via ID and then performs post sign-in enrichment
  /// like auto-populating the driver's emergency contact from a linked relative.
  Future<UserCredential> signInWithIdNumberAndEnrich({
    required String idNumber,
    required String password,
  }) async {
    final cred = await signInWithIdNumber(
      idNumber: idNumber,
      password: password,
    );
    try {
      final uid = cred.user?.uid;
      if (uid != null) {
        // Best-effort; does nothing if not a driver or no relatives yet.
        await DbService.instance.ensureDriverEmergencyContact(uid);
      }
    } catch (_) {}
    return cred;
  }

  Future<UserCredential> createAccount({
    required String email,
    required String password,
  }) async {
    return await firebaseAuth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  Future<void> signOut() async {
    await firebaseAuth.signOut();
  }

  Future<void> resetPassword({required String email}) async {
    await firebaseAuth.sendPasswordResetEmail(email: email);
  }

  Future<void> updateUsername({required String newusername}) async {
    await currentUser?.updateDisplayName(newusername);
  }

  /// Reauthenticate the current user or sign in if no user is signed in.
  /// Useful for sensitive operations like updating the password.
  Future<void> reauthenticateOrSignIn({
    required String email,
    required String password,
  }) async {
    final credential = EmailAuthProvider.credential(
      email: email,
      password: password,
    );
    final user = currentUser;
    if (user == null) {
      // Not signed in yet – sign in first
      await firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } else {
      // Ensure recent login
      await user.reauthenticateWithCredential(credential);
    }
  }

  /// Update the currently signed-in user's password.
  /// Caller must ensure the user has recently reauthenticated.
  Future<void> updatePassword({required String newPassword}) async {
    final user = currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'no-current-user',
        message: 'No user is currently signed in.',
      );
    }
    await user.updatePassword(newPassword);
  }

  Future<void> deleteAccount({
    required String email,
    required String password,
  }) async {
    AuthCredential credential = EmailAuthProvider.credential(
      email: email,
      password: password,
    );
    await currentUser?.reauthenticateWithCredential(credential);
    final uid = currentUser?.uid;
    try {
      if (uid != null) {
        await _deleteUserFirestoreData(uid);
      }
    } catch (_) {
      // Best-effort: continue with auth deletion even if Firestore cleanup fails.
    }
    await currentUser?.delete();
    await firebaseAuth.signOut();
  }

  /// Internal: remove Firestore data for a user (profile doc, subcollections,
  /// ids mapping). This operates best-effort; failures are allowed to bubble to caller.
  Future<void> _deleteUserFirestoreData(String uid) async {
    final fs = FirebaseFirestore.instance;
    final userRef = fs.collection('users').doc(uid);
    final userSnap = await userRef.get();
    String? idNumber;
    if (userSnap.exists) {
      idNumber = (userSnap.data() ?? const {})['idNumber'] as String?;
    }
    // Delete subcollections (fatigueEvents, criticalAlerts)
    Future<void> deleteCollection(Query col) async {
      final batch = fs.batch();
      final snaps = await col.get();
      for (final d in snaps.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }

    try {
      await deleteCollection(userRef.collection('fatigueEvents'));
    } catch (_) {}
    try {
      await deleteCollection(userRef.collection('criticalAlerts'));
    } catch (_) {}
    // Delete user profile
    try {
      await userRef.delete();
    } catch (_) {}
    // Delete ids mapping doc if idNumber known
    if (idNumber != null && idNumber.isNotEmpty) {
      try {
        await fs.collection('ids').doc(idNumber).delete();
      } catch (_) {}
    }
  }
}
