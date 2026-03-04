import 'package:cloud_firestore/cloud_firestore.dart';

/// Result summary for an ID mapping backfill run.
class IdBackfillResult {
  final int scanned;
  final int created;
  final int updated;
  final int skipped; // already had mapping
  final int errors;
  final Duration elapsed;

  const IdBackfillResult({
    required this.scanned,
    required this.created,
    required this.updated,
    required this.skipped,
    required this.errors,
    required this.elapsed,
  });

  @override
  String toString() =>
      'Backfill: scanned=$scanned created=$created updated=$updated skipped=$skipped errors=$errors elapsed=${elapsed.inMilliseconds}ms';
}

/// Service that (re)builds the `ids/{idNumber}` -> { uid, email } mapping
/// from the authoritative `users` collection.
///
/// This is safe to run multiple times; existing correct mappings are skipped
/// (or updated if the cached email differs).
class IdBackfillService {
  IdBackfillService._();
  static final instance = IdBackfillService._();

  final _fs = FirebaseFirestore.instance;

  Future<IdBackfillResult> backfill({int? hardLimit}) async {
    final sw = Stopwatch()..start();
    int scanned = 0, created = 0, updated = 0, skipped = 0, errors = 0;

    Query query = _fs.collection('users');
    if (hardLimit != null) query = query.limit(hardLimit);
    final snap = await query.get();

    for (final doc in snap.docs) {
      scanned++;
      final data =
          doc.data() as Map<String, dynamic>? ?? const <String, dynamic>{};
      final idNumber = (data['idNumber'] as String?)?.trim();
      final email = (data['email'] as String?)?.trim();
      if (idNumber == null ||
          idNumber.isEmpty ||
          email == null ||
          email.isEmpty) {
        skipped++; // nothing we can do; malformed record
        continue;
      }
      try {
        final idRef = _fs.collection('ids').doc(idNumber);
        final idSnap = await idRef.get();
        if (!idSnap.exists) {
          await idRef.set({
            'uid': doc.id,
            'email': email,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          created++;
        } else {
          final idData = idSnap.data() ?? {};
          final existingEmail = (idData['email'] as String?)?.trim();
          final existingUid = idData['uid'] as String?;
          if (existingUid != doc.id) {
            // Only update if empty or matches; do not overwrite another uid silently
            // Treat as error to surface potential collision.
            errors++;
            continue;
          }
          if (existingEmail == null || existingEmail.isEmpty) {
            await idRef.set({
              'email': email,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            updated++;
          } else if (existingEmail != email) {
            await idRef.set({
              'email': email,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            updated++;
          } else {
            skipped++;
          }
        }
      } catch (_) {
        errors++;
      }
    }

    sw.stop();
    return IdBackfillResult(
      scanned: scanned,
      created: created,
      updated: updated,
      skipped: skipped,
      errors: errors,
      elapsed: sw.elapsed,
    );
  }
}
