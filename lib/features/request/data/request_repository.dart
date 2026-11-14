import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
// RELEASED (Step 9): kDebugMode, NOT debugPrint.
//
// `debugPrint` is NOT stripped from a release build, so every one of these
// lines shipped to the Play Store and wrote timings to logcat, which any app
// with READ_LOGS or an adb-attached device could read. Gating on kDebugMode
// makes them compile out of the release binary entirely.
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import '../../chat/data/chat_repository.dart';
import '../../chat/models/chat_summary.dart';
import '../../notifications/data/notification_api.dart';
import '../../notifications/data/push_api.dart';
import '../models/project_request.dart';
import '../../../services/rating_service.dart';

class RequestRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  RequestRepository({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _requestsCollection =>
      _firestore.collection('requests');

  Future<ProjectRequest> createRequest({
    required String title,
    required String description,
    required DateTime finalSubmissionDate,
  }) async {
    final totalStopwatch = Stopwatch()..start();
    if (kDebugMode) debugPrint('[RequestRepository] createRequest START');

    final user = _auth.currentUser;
    if (user == null) throw Exception('Not signed in');

    // Read user profile
    final userReadSw = Stopwatch()..start();
    final userDoc = await _firestore.collection('users').doc(user.uid).get();
    if (kDebugMode) {
      debugPrint(
        '[RequestRepository] user read took ${userReadSw.elapsedMilliseconds}ms',
      );
    }

    final userData = userDoc.data()!;

    final now = Timestamp.now();
    final chatId = user.uid;

    // chatId is stored ON THE REQUEST because requests are immutable in the
    // Firestore rules (`update: if false`), so it has to be written at creation
    // time rather than patched afterwards.
    final requestData = {
      'uid': user.uid,
      'studentName': userData['name'] as String? ?? '',
      'college': userData['college'] as String? ?? '',
      'department': userData['department'] as String? ?? '',
      'email': user.email ?? userData['email'] as String? ?? '',
      'title': title,
      'description': description,
      'finalSubmissionDate': Timestamp.fromDate(finalSubmissionDate),
      'status': 'New',
      'chatId': chatId,
      // Starts unseen so the owner's inbox shows the dot and the badge until
      // they open it. The rules allow this to be absent, but sending it
      // explicitly is what makes the behaviour deterministic.
      'seenByOwner': false,
      'createdAt': now,
      'updatedAt': now,
    };

    // The request document, the chat summary and the request card in the chat
    // all land in ONE batch, so a submitted request and its chat message can
    // never disagree.
    final chatRepository = ChatRepository(firestore: _firestore);
    final exists = await chatRepository.chatExists(chatId);

    final writeSw = Stopwatch()..start();
    final batch = _firestore.batch();
    final requestRef = _requestsCollection.doc();
    batch.set(requestRef, requestData);

    chatRepository.writeChatDocument(
      batch,
      chatId: chatId,
      chatExists: exists,
      identity: ChatIdentity(
        uid: user.uid,
        name: requestData['studentName'] as String,
        college: requestData['college'] as String,
        department: requestData['department'] as String,
        photoUrl: userData['photoUrl'] as String? ?? user.photoURL,
      ),
      lastMessageText: 'Request: $title',
      senderRole: 'student',
    );
    chatRepository.writeRequestMessage(
      batch,
      chatId,
      senderUid: user.uid,
      request: ChatRequestRef(
        id: requestRef.id,
        title: title,
        college: requestData['college'] as String,
        finalSubmissionDate: Timestamp.fromDate(finalSubmissionDate),
      ),
    );

    await batch.commit();
    if (kDebugMode) {
      debugPrint(
        '[RequestRepository] write add took ${writeSw.elapsedMilliseconds}ms',
      );
    }

    // Build locally - NO read-back
    final request = ProjectRequest(
      id: requestRef.id,
      uid: user.uid,
      studentName: requestData['studentName'] as String,
      college: requestData['college'] as String,
      department: requestData['department'] as String,
      email: requestData['email'] as String,
      title: title,
      description: description,
      finalSubmissionDate: requestData['finalSubmissionDate'] as Timestamp,
      status: 'New',
      chatId: chatId,
      createdAt: now,
      updatedAt: now,
      seenByOwner: false,
    );

    // CHANGED (Step 24): Record rating eligibility after successful request.
    // This is safe because the Firestore write is already committed;
    // the callback is unawaited and cannot break the submission flow.
    RatingService.recordRequestEligibility(request.id);

    if (kDebugMode) {
      debugPrint(
        '[RequestRepository] createRequest TOTAL took ${totalStopwatch.elapsedMilliseconds}ms',
      );
    }

    // After the write, and never awaited: the request is already stored, so a
    // failed push must not turn a successful submission into an error. The
    // function re-reads this request with the caller's token and proves it.
    //
    // Both paths fire: the bell row and the real push. No recipient is sent,
    // because the caller is a student and the server forces the owner anyway.
    _notifyStudentToOwner(request.id);

    return request;
  }

  /// A student submitted a request: the owner is the only possible recipient.
  //
  // No recipient is sent, because the caller is a student and the server forces
  // the owner regardless of what a client asks for.
  void _notifyStudentToOwner(String requestId) {
    unawaited(
      _retry(() async {
        await notifyPush(type: PushEventType.newRequest, requestId: requestId);
      }, label: 'notify-push'),
    );

    unawaited(
      _retry(() async {
        final result = await sendPushNotification(
          kind: PushKind.newRequest,
          requestId: requestId,
          // A request is created once, so its id IS the unique event.
          eventId: 'req-$requestId',
        );
        if (kDebugMode) {
          debugPrint(
            '[sendPush] new_request -> reason=${result.reason.name} '
            'sent=${result.sent}',
          );
        }
      }, label: 'send-push'),
    );
  }

  /// Runs [action] and retries once after a short pause if it threw.
  ///
  /// One retry, because a single dropped request on a flaky connection is the
  /// most common reason a notification "never arrived". The caller must not
  /// await this: the Firestore write is already committed and a notification
  /// failure must never surface as a failed submission.
  static Future<void> _retry(
    Future<void> Function() action, {
    required String label,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await action();
        return;
      } catch (error) {
        if (kDebugMode) {
          debugPrint('[$label] attempt ${attempt + 1} failed: $error');
        }
        if (attempt == 0) {
          await Future<void>.delayed(Duration(milliseconds: 600));
        }
      }
    }
  }

  Stream<List<ProjectRequest>> watchMyRequests() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value([]);

    return _requestsCollection
        .where('uid', isEqualTo: user.uid)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map(ProjectRequest.fromFirestore).toList(),
        );
  }

  /// Forces a token refresh so Firestore calls carry a fresh credential.
  Future<void> _requireSignedIn() async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('You must be signed in.');
    await user.getIdToken();
  }

  // ---------------------------------------------------------------------
  // OWNER â€” everything below is owner-only and allowed by the Firestore rules.
  // ---------------------------------------------------------------------

  /// Every request, newest first.
  ///
  /// A SINGLE `orderBy('createdAt')` on purpose: adding a `where` here would
  /// need a composite index, which this project deliberately does not have.
  /// Filtering, search and the deadline sort all happen client-side.
  Stream<List<ProjectRequest>> watchAllRequests() {
    return _requestsCollection
        .orderBy('createdAt', descending: true)
        .limit(200)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map(ProjectRequest.fromFirestore).toList(),
        );
  }

  /// Whether this student has ever started a conversation.
  ///
  /// Used before "Open chat": older requests were submitted before the chat
  /// document existed, and navigating to a non-existent chat would leave the
  /// owner on an empty screen.
  Future<bool> chatExists(String studentUid) async {
    final snap = await _firestore.collection('chats').doc(studentUid).get();
    return snap.exists;
  }

  /// Owner updates. Only the keys allowed by the rules are ever written.
  ///
  /// NOTE: these never go through `ProjectRequest.toFirestore()`, which strips
  /// nulls â€” that would DELETE `quotedPrice` instead of clearing it, and
  /// clearing has to be an explicit null.
  Future<void> updateStatus(String requestId, String status) async {
    await _requireSignedIn();
    await _requestsCollection.doc(requestId).update({
      'status': status,
      'statusUpdatedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _notifyOwner(
      kind: PushKind.requestStatus,
      requestId: requestId,
      label: 'request_status',
    );
  }

  /// Sets or clears the quoted price. Pass null to clear it.
  ///
  /// `statusUpdatedAt` is written here as well as in [updateStatus]: the notify
  /// Edge Function uses it as the proof that this owner really just touched
  /// this request, and without it a price change could never be notified.
  /// The rules already allow the key.
  Future<void> setQuotedPrice(String requestId, int? rupees) async {
    await _requireSignedIn();
    await _requestsCollection.doc(requestId).update({
      'quotedPrice': rupees,
      'statusUpdatedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _notifyOwner(
      kind: PushKind.priceQuote,
      requestId: requestId,
      label: 'price_quote',
    );
  }

  /// Marks a request as opened by the owner, which clears its unread dot.
  Future<void> markSeen(String requestId) async {
    await _requireSignedIn();
    await _requestsCollection.doc(requestId).update({
      'seenByOwner': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Fires BOTH notification paths for one owner action on a request.
  ///
  /// `notifyPush` writes the bell row; `sendPushNotification` delivers the real
  /// push. Both are unawaited and independent, with one retry, and neither can
  /// fail the owner's tap — the Firestore update has already been committed.
  ///
  /// The recipient is read back from the request document rather than passed in
  /// by the caller, so a bug cannot push to the wrong student.
  void _notifyOwner({
    required PushKind kind,
    required String requestId,
    required String label,
  }) {
    unawaited(
      _retry(() async {
        await notifyPush(
          type: PushEventType.requestUpdate,
          requestId: requestId,
        );
      }, label: 'notify-push'),
    );

    unawaited(
      _retry(() async {
        // The recipient is read back from the request document rather than passed
        // in by the caller, so a bug cannot push to the wrong student.
        final snap = await _requestsCollection.doc(requestId).get();
        final uid = snap.data()?['uid'];
        if (uid is! String || uid.isEmpty) return;

        final result = await sendPushNotification(
          kind: kind,
          recipientId: uid,
          requestId: requestId,
          // The VERSION matters: without it two status changes to the same
          // request would share a dedupe key and the second would be
          // silently dropped as a duplicate.
          eventId: '$label-$requestId-${DateTime.now().millisecondsSinceEpoch}',
        );
        if (kDebugMode) {
          debugPrint(
            '[sendPush] $label -> reason=${result.reason.name} '
            'sent=${result.sent}',
          );
        }
      }, label: 'send-push'),
    );
  }
}
