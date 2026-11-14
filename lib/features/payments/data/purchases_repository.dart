import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/purchase.dart';

/// Reads the signed-in student's purchase records.
///
/// There is deliberately NO write path here. `purchases` is written only by the
/// service account and every client write is denied by `firestore.rules`, so
/// this class can only ever observe what the backend recorded — it cannot
/// create, promote or alter a purchase.
class PurchasesRepository {
  final FirebaseFirestore firestore;

  PurchasesRepository(this.firestore);

  CollectionReference<Map<String, dynamic>> get _purchases =>
      firestore.collection('purchases');

  /// Every COMPLETED purchase belonging to [uid], newest first.
  ///
  /// The query filters on `studentUid` alone, for two reasons:
  ///
  ///   * It is the one shape the security rule can PROVE. The rule allows a
  ///     read only when `resource.data.studentUid == request.auth.uid`, and a
  ///     query constrained to exactly that value is provably within it. An
  ///     unfiltered collection query is refused outright (rules test P10), and
  ///     a query filtered to someone else's uid is refused too (rules test
  ///     P14).
  ///   * It needs no composite index. Adding `status` or an `orderBy` would.
  ///
  /// The rows are then narrowed by [selectVerifiedForStudent], which drops
  /// anything that is not `verified` and anything that somehow belongs to
  /// another student.
  Future<List<Purchase>> fetchVerifiedForStudent(String uid) async {
    if (uid.isEmpty) return const <Purchase>[];

    final snapshot = await _purchases.where('studentUid', isEqualTo: uid).get();

    final parsed = <Purchase>[];
    for (final doc in snapshot.docs) {
      try {
        parsed.add(Purchase.fromFirestore(doc));
      } on Object {
        // One malformed record must not empty the whole list.
      }
    }

    return selectVerifiedForStudent(uid, parsed);
  }

  /// The pure, testable half of [fetchVerifiedForStudent].
  ///
  /// Keeps only the purchases that are BOTH `verified` (a completed,
  /// server-confirmed payment) and owned by [uid], newest first. The uid check
  /// is defence in depth: the rule already guarantees the query only returns
  /// the caller's documents, so even a rule regression could not show one
  /// student another's purchase through this code.
  static List<Purchase> selectVerifiedForStudent(
    String uid,
    Iterable<Purchase> purchases,
  ) {
    final result = purchases
        .where((p) => p.studentUid == uid && p.isVerified)
        .toList();
    result.sort((a, b) => b.purchasedAt.compareTo(a.purchasedAt));
    return result;
  }
}
