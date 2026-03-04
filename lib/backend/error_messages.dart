import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart' as fcore;

class ErrorMessages {
  static String from(Object error) {
    // Firebase Auth
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'invalid-email':
          return 'That email address looks invalid.';
        case 'user-disabled':
          return 'This account has been disabled.';
        case 'user-not-found':
          return 'No account found for that email.';
        case 'wrong-password':
          return 'Incorrect password. Please try again.';
        case 'email-already-in-use':
          return 'An account with this email already exists.';
        case 'weak-password':
          return 'Password is too weak. Use at least 6 characters.';
        case 'network-request-failed':
          return 'Network error. Check your connection and try again.';
        case 'too-many-requests':
          return 'Too many attempts. Please wait a moment and try again.';
        default:
          return error.message ?? 'Authentication error (${error.code}).';
      }
    }

    // Firebase (e.g., Firestore) generic exceptions
    if (error is fcore.FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'Permission denied saving your profile. Please contact support.';
        case 'unavailable':
          return 'Service temporarily unavailable. Please try again.';
        case 'already-exists':
          return 'That record already exists.';
        default:
          return error.message ?? 'A Firebase error occurred (${error.code}).';
      }
    }

    // Generic
    return 'Something went wrong. Please try again.';
  }
}
