import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_notification.dart';

/// Reads and tidies `users/{uid}/notifications`.
///
/// The client can only mark rows read and delete them; every other write is
/// refused by the Firestore rules and comes from the notify-push function
/// using a service account.
class NotificationRepository {
  final FirebaseFirestore _firestore;

  NotificationRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _collection(String uid) =>
      _firestore.collection('users').doc(uid).collection('notifications');

  /// The live list, newest first.
  ///
  /// `limit` is deliberately part of the query rather than a Dart `.take()` so
  /// the server does the cutting, and it grows when the user asks for more.
  /// Ordered by `updatedAt` because a grouped chat row's `createdAt` is its
  /// first event and would sort it out of place.
  Stream<List<AppNotification>> watchNotifications(
    String uid, {
    int limit = 50,
  }) {
    return _collection(uid)
        .orderBy('updatedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(AppNotification.fromFirestore)
              .toList(growable: false),
        );
  }

  /// Marks one row read. The only field a client may write.
  Future<void> markRead(String uid, String id) async {
    await _collection(uid).doc(id).update({'read': true});
  }

  /// Marks every row read with a single batched write.
  Future<void> markAllRead(String uid, List<AppNotification> items) async {
    final unread = items.where((item) => !item.read).toList(growable: false);
    if (unread.isEmpty) return;

    final batch = _firestore.batch();
    for (final item in unread) {
      batch.update(_collection(uid).doc(item.id), {'read': true});
    }
    await batch.commit();
  }

  Future<void> delete(String uid, String id) async {
    await _collection(uid).doc(id).delete();
  }

  Future<void> clearAll(String uid, List<AppNotification> items) async {
    if (items.isEmpty) return;

    // Batched and capped: the Firestore write limit is 500 operations per
    // commit, and clearing a long list must never blow past it.
    for (var i = 0; i < items.length; i += 400) {
      final batch = _firestore.batch();
      for (final item in items.skip(i).take(400)) {
        batch.delete(_collection(uid).doc(item.id));
      }
      await batch.commit();
    }
  }

  /// Deletes loaded rows older than [maxAge].
  ///
  /// Bounded to [maxDeletes] per call so opening the page can never turn into
  /// an unbounded burst of writes, which is what the free-tier write budget is
  /// actually spent on.
  Future<int> pruneOld(
    String uid,
    List<AppNotification> items, {
    Duration maxAge = const Duration(days: 30),
    int maxDeletes = 50,
  }) async {
    final cutoff = DateTime.now().subtract(maxAge);
    final stale = items
        .where((item) => item.updatedAt.isBefore(cutoff))
        .take(maxDeletes)
        .toList(growable: false);
    if (stale.isEmpty) return 0;

    final batch = _firestore.batch();
    for (final item in stale) {
      batch.delete(_collection(uid).doc(item.id));
    }
    await batch.commit();
    return stale.length;
  }

  /// Hard cap on how many rows one user may accumulate.
  ///
  /// Firestore has no TTL on the free plan, so old rows have to go from the
  /// client. Only rows already loaded are considered, so this costs nothing
  /// extra to read.
  Future<int> enforceCap(
    String uid,
    List<AppNotification> items, {
    int maxRows = 200,
  }) async {
    if (items.length <= maxRows) return 0;
    final excess = items.sublist(maxRows);
    final batch = _firestore.batch();
    for (final item in excess) {
      batch.delete(_collection(uid).doc(item.id));
    }
    await batch.commit();
    return excess.length;
  }
}
