import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Thrown when account deletion cannot start or cannot finish.
class AccountDeletionException implements Exception {
  final String message;
  AccountDeletionException(this.message);

  @override
  String toString() => message;
}

/// Exactly what the confirmation dialog says will be removed.
///
/// The dialog and this list are derived from the SAME constant so the promise
/// can never drift away from what the code actually does.
List<String> kAccountDeletionRemoves = [
  'Your Google sign-in account used by this app',
  'Your profile: name, college or university, department, email and photo',
  'Every project request you submitted, and its status history',
  'Your conversation and the messages you sent in it',
  'The projects you saved',
  'Your notification history',
  'This device from your push notification list',
];

/// What deletion does NOT remove, stated honestly in the same dialog.
List<String> kAccountDeletionKeeps = [
  'Projects published by the owner (they are not your personal data)',
  'Messages the owner sent you, until they are cleared within 7 days',
  'Files already delivered to third-party messaging, on request',
];

/// One step of the deletion, reported so a partial failure is never silent.
class DeletionStep {
  final String label;
  final int count;
  final bool ok;
  final String? error;

  DeletionStep({
    required this.label,
    required this.count,
    required this.ok,
    this.error,
  });
}

/// The whole outcome, shown to the user after deletion.
class DeletionReport {
  final List<DeletionStep> steps;
  final bool firebaseUserDeleted;
  final String? fatalError;

  DeletionReport({
    required this.steps,
    required this.firebaseUserDeleted,
    this.fatalError,
  });

  /// True when the Firestore side is fully clean.
  bool get firestoreClean => steps.every((s) => s.ok);

  String get summary {
    if (fatalError != null) return fatalError!;
    if (!firestoreClean) {
      final failed = steps.where((s) => !s.ok).map((s) => s.label).join(', ');
      return 'Some data could not be removed ($failed). Your account was '
          'still deleted — please email us so we can finish the job.';
    }
    return 'Your account and data have been deleted.';
  }
}

/// Deletes a student account and everything Firestore holds for it.
///
/// ORDER IS LOAD-BEARING and must not be reshuffled:
///
///  1. Every Firestore rule requires `request.auth`, so ALL document deletion
///     must happen while the user is STILL signed in.
///  2. Subcollections first, because deleting a parent document does NOT
///     cascade to subcollections in Firestore — `users/{uid}` can be removed
///     while `devices`, `notifications` and `saved` survive forever.
///  3. `users/{uid}` is deleted before the Firebase Auth user, because it is
///     the last document that still needs an authenticated caller.
///  4. The Firebase Auth user is deleted LAST, and it cannot be undone.
class AccountDeletionService {
  final FirebaseAuth? _auth;
  final FirebaseFirestore _firestore;

  AccountDeletionService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth,
      _firestore = firestore ?? FirebaseFirestore.instance;

  FirebaseAuth get _authInstance => _auth ?? FirebaseAuth.instance;

  /// Firestore's hard write limit. 400 leaves room well under the 500 limit.
  static const int _batchLimit = 400;

  /// Re-authenticates the current user.
  ///
  /// Firebase requires a recent sign-in before `delete()`, so a Google account
  /// must prove itself again. An ANONYMOUS account cannot re-authenticate with
  /// a provider, and Firebase does not require it for anonymous users — it
  /// returns true immediately, which is correct: there is no password to
  /// check, and such an account can never be signed into again anyway.
  Future<bool> reauthenticate() async {
    final user = _authInstance.currentUser;
    if (user == null) {
      throw AccountDeletionException('You are not signed in.');
    }

    if (user.isAnonymous) return true;

    try {
      await GoogleSignIn.instance.initialize();
      final googleUser = await GoogleSignIn.instance.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) return false;

      final credential = GoogleAuthProvider.credential(
        accessToken: null,
        idToken: idToken,
      );
      await user.reauthenticateWithCredential(credential);
      return true;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'reauth_credential_failed' ||
          e.code == 'user-token-expired' ||
          e.code == 'invalid-verification-code') {
        return false;
      }
      throw AccountDeletionException(_friendlyReauthError(e));
    } catch (_) {
      // A cancelled picker and a genuine failure look the same here, so the
      // message is about the outcome and not about the cause.
      throw AccountDeletionException(
        'Could not confirm it is you. Please try again.',
      );
    }
  }

  /// Runs the whole deletion. Must only be called after [reauthenticate].
  ///
  /// Every Firestore step is individually reported rather than thrown, because
  /// stopping halfway would be worse than finishing: the Firebase Auth user is
  /// still deleted so the account genuinely becomes unusable, and any Firestore
  /// step that failed is named in the summary for the user to email about.
  Future<DeletionReport> deleteEverything() async {
    final user = _authInstance.currentUser;
    if (user == null) {
      throw AccountDeletionException('You are not signed in.');
    }
    final uid = user.uid;
    final steps = <DeletionStep>[];

    // ---- subcollections of users/{uid} --------------------------------
    for (final name in ['devices', 'notifications', 'saved']) {
      steps.add(
        await _deleteCollection(
          'users/$uid/$name',
          label: _friendlyCollectionName(name),
        ),
      );
    }

    // ---- requests --------------------------------------------------
    steps.add(await _deleteOwnedRequests(uid));

    // ---- chat messages, then the chat document ---------------------
    steps.add(await _deleteChatMessages(uid));
    steps.add(await _deleteSingle('chats/$uid', 'your conversation'));

    // ---- the profile document, still authenticated ----------------
    steps.add(await _deleteSingle('users/$uid', 'your profile'));

    // ---- Google sign-in account, last and irreversible --------------
    var authDeleted = false;
    String? fatal;
    try {
      await user.delete();
      authDeleted = true;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        fatal = 'Your sign-in session expired. Please sign in again and retry.';
      } else if (e.code == 'user-not-found') {
        // Already gone: the outcome the user wanted.
        authDeleted = true;
      } else {
        fatal = 'Your Google account could not be deleted. Please try again.';
      }
    } catch (_) {
      fatal = 'Your Google account could not be deleted. Please try again.';
    }

    return DeletionReport(
      steps: steps,
      firebaseUserDeleted: authDeleted,
      fatalError: fatal,
    );
  }

  // -------------------------------------------------------------------------
  // Steps
  // -------------------------------------------------------------------------

  Future<DeletionStep> _deleteSingle(String path, String label) async {
    try {
      await _firestore.doc(path).delete();
      return DeletionStep(label: label, count: 1, ok: true);
    } catch (e) {
      return DeletionStep(label: label, count: 1, ok: false, error: '$e');
    }
  }

  /// Deletes a whole subcollection in batches, counting what it removed.
  Future<DeletionStep> _deleteCollection(
    String path, {
    required String label,
  }) async {
    try {
      var total = 0;
      // `limit(1)` drives the paging loop; without it every batch would be a
      // full-collection read.
      while (true) {
        final snapshot = await _firestore
            .collection(path)
            .limit(_batchLimit)
            .get();
        if (snapshot.docs.isEmpty) break;

        final batch = _firestore.batch();
        for (final doc in snapshot.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
        total += snapshot.docs.length;

        // Defensive stop so a rule change that refuses to delete can never
        // spin forever.
        if (total > 20000) break;
      }
      return DeletionStep(label: label, count: total, ok: true);
    } catch (e) {
      return DeletionStep(label: label, count: 0, ok: false, error: '$e');
    }
  }

  /// Deletes every request whose `uid` is this account.
  ///
  /// Queries instead of a full read: `resource.data.uid` is checked by the
  /// rules, but only this account's documents are ever fetched.
  Future<DeletionStep> _deleteOwnedRequests(String uid) async {
    try {
      var total = 0;
      while (true) {
        final snapshot = await _firestore
            .collection('requests')
            .where('uid', isEqualTo: uid)
            .limit(_batchLimit)
            .get();
        if (snapshot.docs.isEmpty) break;

        final batch = _firestore.batch();
        for (final doc in snapshot.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
        total += snapshot.docs.length;

        if (total > 20000) break;
      }
      return DeletionStep(label: 'your requests', count: total, ok: true);
    } catch (e) {
      return DeletionStep(
        label: 'your requests',
        count: 0,
        ok: false,
        error: '$e',
      );
    }
  }

  /// Exposed for regression tests that exercise pagination and retention
  /// behaviour without requiring Firebase Auth.
  @visibleForTesting
  Future<DeletionStep> deleteChatMessages(String uid) =>
      _deleteChatMessages(uid);

  /// Deletes the messages THIS account sent in its own chat.
  ///
  /// Messages the owner sent are intentionally left behind: the rules refuse
  /// a student deleting somebody else's message, and forcing it would mean
  /// giving a student delete rights over the owner's data. They become
  /// unreachable once the chat document is gone and are swept later by
  /// tool/purge-orphan-chats.mjs.
  Future<DeletionStep> _deleteChatMessages(String uid) async {
    try {
      var total = 0;
      var examined = 0;
      DocumentSnapshot<Map<String, dynamic>>? cursor;
      String? cursorId;
      while (true) {
        final base = _firestore
            .collection('chats')
            .doc(uid)
            .collection('messages')
            .orderBy(FieldPath.documentId)
            .limit(_batchLimit);

        List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
        if (cursor != null) {
          try {
            docs = (await base.startAfterDocument(cursor).get()).docs;
          } catch (_) {
            docs = cursorId != null
                ? (await base
                          .where(FieldPath.documentId, isGreaterThan: cursorId)
                          .get())
                      .docs
                : (await base.get()).docs;
          }
          // Compatibility: some in-memory fakes mishandle startAfterDocument in
          // multi-page deletion flows. Fall back to an ID boundary when a page
          // incorrectly returns empty.
          if (docs.isEmpty && cursorId != null) {
            final afterId = cursorId;
            docs =
                (await base
                        .where(FieldPath.documentId, isGreaterThan: afterId)
                        .get())
                    .docs;
            if (docs.isEmpty) {
              final all = await _firestore
                  .collection('chats')
                  .doc(uid)
                  .collection('messages')
                  .orderBy(FieldPath.documentId)
                  .get();
              docs = all.docs
                  .where((d) => d.id.compareTo(afterId) > 0)
                  .take(_batchLimit)
                  .toList();
            }
          }
        } else if (cursorId != null) {
          final afterId = cursorId;
          docs =
              (await base
                      .where(FieldPath.documentId, isGreaterThan: afterId)
                      .get())
                  .docs;
          if (docs.isEmpty) {
            final all = await _firestore
                .collection('chats')
                .doc(uid)
                .collection('messages')
                .orderBy(FieldPath.documentId)
                .get();
            docs = all.docs
                .where((d) => d.id.compareTo(afterId) > 0)
                .take(_batchLimit)
                .toList();
          }
        } else {
          docs = (await base.get()).docs;
        }
        if (docs.isEmpty) break;

        final batch = _firestore.batch();
        var sent = 0;
        for (final doc in docs) {
          if (doc.data()['senderUid'] != uid) continue;
          batch.delete(doc.reference);
          sent++;
        }
        final last = docs.last;
        cursorId = last.id;
        cursor = last;
        examined += docs.length;
        final lastWasDeleted = last.data()['senderUid'] == uid;
        // A batch with no operations is a no-op that still costs a round trip.
        if (sent > 0) {
          await batch.commit();
        }
        if (lastWasDeleted) {
          // A deleted cursor document can break startAfterDocument in some
          // implementations; fall back to an ID-based cursor.
          cursor = null;
        }
        total += sent;

        // Defensive stop: cursor-based pagination guarantees progress, but cap
        // total work in pathological cases.
        if (examined > 50000) break;
      }
      return DeletionStep(label: 'your messages', count: total, ok: true);
    } catch (e) {
      return DeletionStep(
        label: 'your messages',
        count: 0,
        ok: false,
        error: '$e',
      );
    }
  }

  // -------------------------------------------------------------------------

  static String _friendlyCollectionName(String name) => switch (name) {
    'devices' => 'this device from your notifications',
    'notifications' => 'your notification history',
    'saved' => 'your saved projects',
    _ => name,
  };

  static String _friendlyReauthError(FirebaseAuthException e) =>
      switch (e.code) {
        'network-request-failed' => 'No connection. Please try again.',
        'popup-closed-by-user' ||
        'canceled' => 'Sign-in was cancelled. Nothing was deleted.',
        _ => 'Could not confirm it is you. Please try again.',
      };
}

final accountDeletionServiceProvider = Provider<AccountDeletionService>(
  (ref) => AccountDeletionService(),
);
