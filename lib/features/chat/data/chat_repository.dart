import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../../notifications/data/notification_api.dart';
import '../../notifications/data/push_api.dart';
import '../../payments/data/payment_api.dart';
import '../models/chat_message.dart';
import '../models/chat_summary.dart';

/// Everything about the chat document that the owner header needs.
class ChatIdentity {
  final String uid;
  final String name;
  final String college;
  final String department;
  final String? photoUrl;

  ChatIdentity({
    required this.uid,
    required this.name,
    required this.college,
    required this.department,
    this.photoUrl,
  });
}

/// Firestore-only chat access. Every write that touches a chat goes through a
/// single batch so the message document and the chat summary can never drift.
///
/// Queries deliberately use ONE `orderBy` and never combine `where` with
/// `orderBy`, so the app needs no composite Firestore indexes.
class ChatRepository {
  final FirebaseFirestore firestore;

  ChatRepository({required this.firestore});

  static const int pageSize = 50;

  CollectionReference<Map<String, dynamic>> get _chats =>
      firestore.collection('chats');

  DocumentReference<Map<String, dynamic>> _chatRef(String chatId) =>
      _chats.doc(chatId);

  CollectionReference<Map<String, dynamic>> _messages(String chatId) =>
      _chatRef(chatId).collection('messages');

  /// Fires BOTH notification paths for one message, independently.
  ///
  /// `notify-push` writes the in-app Notification Center row (the bell).
  /// `send-push` delivers the real push, including when the app is closed.
  ///
  /// Both are fire-and-forget and neither can fail the send: the message is
  /// already committed to Firestore by the time this runs, so a notification
  /// problem must never make the user think their message was lost. Each gets
  /// exactly one retry, because a dropped request on a flaky connection is the
  /// most common cause of a notification that "didn't arrive".
  void _notifyBoth({
    required String chatId,
    required String messageId,
    String? recipientId,
  }) {
    unawaited(
      _withRetry(
        () => notifyPush(
          type: PushEventType.chatMessage,
          chatId: chatId,
          messageId: messageId,
        ),
        label: 'notify-push',
      ),
    );
    unawaited(
      _withRetry(
        () => sendPushNotification(
          kind: PushKind.chatMessage,
          // chatId IS the student's uid, which is exactly who the owner must
          // notify. A student caller has this ignored server-side.
          recipientId: recipientId ?? chatId,
          chatId: chatId,
          // The Firestore document id IS the unique event. Two messages in the
          // same chat in the same minute now get two different eventIds, so they
          // can never suppress each other, while a retry of THIS message is
          // delivered only once.
          eventId: messageId,
        ),
        label: 'send-push',
      ),
    );
  }

  /// Runs [action], and once more after a short pause if it threw.
  static Future<void> _withRetry(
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

  // ---------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------

  /// Live chat document. Used for the header, the owner banner and the
  /// unread counters.
  Stream<ChatSummary?> watchChat(String chatId) {
    return _chatRef(chatId).snapshots().map(
      (snap) => snap.exists ? ChatSummary.fromFirestore(snap) : null,
    );
  }

  /// Owner inbox. A single orderBy; sorting is repeated client-side so the
  /// order is guaranteed even if the server snapshot arrives out of order.
  /// Chats without any message have no `lastMessageAt` and are not listed.
  Stream<List<ChatSummary>> watchOwnerInbox() {
    return _chats
        .orderBy('lastMessageAt', descending: true)
        .limit(200)
        .snapshots()
        .map((snapshot) {
          final chats = snapshot.docs.map(ChatSummary.fromFirestore).toList()
            ..sort((a, b) {
              final at = a.lastMessageAt?.millisecondsSinceEpoch ?? 0;
              final bt = b.lastMessageAt?.millisecondsSinceEpoch ?? 0;
              return bt.compareTo(at);
            });
          return chats;
        });
  }

  /// Pagination cursors, one per chat.
  ///
  /// The live stream keeps `_olderCursors` pointed at the oldest document it
  /// has seen, which is exactly where the next "load older" page starts. Storing
  /// it here means the screen never has to thread document snapshots around.
  final Map<String, DocumentSnapshot<Map<String, dynamic>>> _olderCursors = {};
  final Map<String, bool> _hasOlder = {};

  /// Realtime window over the newest [limit] messages, oldest first.
  ///
  /// This single stream drives the live list. Older pages (see
  /// [fetchOlderPage]) are loaded once and merged by the screen, so this query
  /// never grows with the conversation and needs no composite index.
  Stream<List<ChatMessage>> watchLatestMessages(
    String chatId, {
    int limit = pageSize,
  }) {
    return _messages(chatId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
          if (snapshot.docs.isNotEmpty) {
            // Firestore answers newest-first; the last document is the oldest.
            _olderCursors[chatId] = snapshot.docs.last;
            _hasOlder[chatId] = snapshot.docs.length == limit;
          }
          // The list renders oldest at the top.
          return snapshot.docs.reversed
              .map(ChatMessage.fromFirestore)
              .toList(growable: false);
        });
  }

  /// Whether more history exists before the newest page.
  bool hasOlderMessages(String chatId) => _hasOlder[chatId] ?? true;

  /// One page of history BEFORE the current cursor. Single orderBy +
  /// startAfter, so no composite index is needed. Returns messages oldest first.
  Future<List<ChatMessage>> fetchOlderPage(String chatId) async {
    final cursor = _olderCursors[chatId];
    if (cursor == null) return [];

    final snapshot = await _messages(chatId)
        .orderBy('createdAt', descending: true)
        .startAfterDocument(cursor)
        .limit(pageSize)
        .get();

    if (snapshot.docs.isEmpty) {
      _hasOlder[chatId] = false;
      return [];
    }

    _olderCursors[chatId] = snapshot.docs.last;
    _hasOlder[chatId] = snapshot.docs.length == pageSize;
    return snapshot.docs.reversed
        .map(ChatMessage.fromFirestore)
        .toList(growable: false);
  }

  /// One page of media-bearing messages, newest first.
  ///
  /// Uses a SINGLE `orderBy('createdAt')` and filters for `media != null` in
  /// Dart. A `where('media', '!=', null)` would need a composite index, which
  /// this project deliberately does not have.
  ///
  /// [before] is the cursor document of the page already loaded; passing it
  /// returns the page above it. [maxMessages] caps how deep the shared-media
  /// page is allowed to walk.
  Future<List<ChatMessage>> fetchMediaMessages(
    String chatId, {
    DocumentSnapshot<Map<String, dynamic>>? before,
    int limit = 100,
  }) async {
    Query<Map<String, dynamic>> query = _messages(
      chatId,
    ).orderBy('createdAt', descending: true).limit(limit);
    if (before != null) query = query.startAfterDocument(before);

    final snapshot = await query.get();
    return snapshot.docs
        .map(ChatMessage.fromFirestore)
        .where((m) => m.media != null)
        .toList(growable: false);
  }

  // ---------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------

  /// Reads the chat document and reports whether it already exists.
  ///
  /// Every write path calls this FIRST and branches on the result: a missing
  /// document is created in full (which is what the `create` rule expects),
  /// an existing one only receives a summary patch. Nothing here ever rewrites
  /// `createdAt` or the identity fields of an existing chat.
  Future<bool> chatExists(String chatId) async {
    final snap = await _chatRef(chatId).get();
    return snap.exists;
  }

  /// The chat document half of every message write.
  ///
  /// When the chat does not exist yet this writes the WHOLE document in one
  /// `set`, with the counters already carrying their post-message values, so
  /// the Firestore `create` rule sees valid final state (a batched
  /// `FieldValue.increment` on top of a create would be evaluated against the
  /// pre-batch value and fail).
  ///
  /// When it does exist this is a merged patch of the summary fields only,
  /// which is exactly the key set the student update rule allows.
  void writeChatDocument(
    WriteBatch batch, {
    required String chatId,
    required bool chatExists,
    required ChatIdentity identity,
    required String lastMessageText,
    required String senderRole,
    ChatProjectRef? lastProject,
  }) {
    // Sending a message never bumps YOUR OWN counter: the student bumps the
    // owner's, the owner bumps the student's.
    final otherCounter = senderRole == 'student'
        ? 'unreadForOwner'
        : 'unreadForStudent';

    if (!chatExists) {
      batch.set(_chatRef(chatId), <String, Object?>{
        'studentUid': identity.uid,
        'studentName': identity.name,
        'college': identity.college,
        'department': identity.department,
        'photoUrl': identity.photoUrl,
        'lastMessageText': lastMessageText,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastSenderRole': senderRole,
        if (lastProject != null) 'lastProject': lastProject.toFirestore(),
        'unreadForOwner': senderRole == 'student' ? 1 : 0,
        'unreadForStudent': senderRole == 'owner' ? 1 : 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return;
    }

    batch.set(_chatRef(chatId), <String, Object?>{
      'lastMessageText': lastMessageText,
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastSenderRole': senderRole,
      if (lastProject != null) 'lastProject': lastProject.toFirestore(),
      otherCounter: FieldValue.increment(1),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Builds one media message document into [batch].
  ///
  /// Used by every media path so the field set can never drift between them.
  /// [text] may be empty (voice/video/file) or hold an image caption; the
  /// rules already allow an empty string.
  ///
  /// Returns the new message id, which the notify Edge Function needs in order
  /// to re-read and prove this exact message.
  String writeMediaMessage(
    WriteBatch batch,
    String chatId, {
    required String senderUid,
    required String senderRole,
    required ChatMessageType type,
    required ChatMediaRef media,
    String text = '',
  }) {
    final ref = _messages(chatId).doc();
    batch.set(ref, <String, dynamic>{
      'senderUid': senderUid,
      'senderRole': senderRole,
      'type': type.name,
      'text': text.trim(),
      'media': media.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'readByOther': false,
    });
    return ref.id;
  }

  /// Posts one media message and updates the chat summary in a single batch.
  ///
  /// `lastMessageText` is the plain-text summary ("Photo", "Voice message",
  /// "Video", "File: name.zip") so the inbox preview is never blank.
  Future<void> sendMediaMessage({
    required String chatId,
    required String senderUid,
    required String senderRole,
    required ChatMessageType type,
    required ChatMediaRef media,
    required ChatIdentity identity,
    String text = '',
  }) async {
    final trimmed = text.trim();
    final exists = await chatExists(chatId);
    final batch = firestore.batch();

    final messageId = writeMediaMessage(
      batch,
      chatId,
      senderUid: senderUid,
      senderRole: senderRole,
      type: type,
      media: media,
      text: trimmed,
    );
    writeChatDocument(
      batch,
      chatId: chatId,
      chatExists: exists,
      identity: identity,
      lastMessageText: type.summaryFor(media),
      senderRole: senderRole,
    );

    await batch.commit();

    // Every media type notifies, in BOTH directions: the bell row and the
    // real push. Neither can fail the send.
    _notifyBoth(chatId: chatId, messageId: messageId);
  }

  /// Cursor document for paging backwards through a chat's messages.
  ///
  /// The shared-media page uses this to keep walking history after the first
  /// page. Same single `orderBy` as everywhere else, so no index is needed.
  Future<DocumentSnapshot<Map<String, dynamic>>?> latestMessageCursor(
    String chatId, {
    int limit = 1,
  }) async {
    final snapshot = await _messages(
      chatId,
    ).orderBy('createdAt', descending: true).limit(limit).get();
    return snapshot.docs.isEmpty ? null : snapshot.docs.last;
  }

  /// Builds a text message document into [batch] (used by every path so the
  /// field set can never drift between them).
  String writeTextMessage(
    WriteBatch batch,
    String chatId, {
    required String senderUid,
    required String senderRole,
    required String text,
    ChatReplyRef? replyTo,
  }) {
    final ref = _messages(chatId).doc();
    batch.set(ref, <String, dynamic>{
      'senderUid': senderUid,
      'senderRole': senderRole,
      'type': 'text',
      'text': text,
      // Optional and additive. The Firestore create rule uses `hasAll`, never
      // `hasOnly`, so an extra key needs no rules change, and a message written
      // without it stays valid forever.
      if (replyTo != null) 'replyTo': replyTo.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'readByOther': false,
    });
    return ref.id;
  }

  /// Posts one text message and updates the chat summary in a single batch.
  Future<void> sendTextMessage({
    required String chatId,
    required String senderUid,
    required String senderRole,
    required String text,
    required ChatIdentity identity,
    ChatReplyRef? replyTo,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final exists = await chatExists(chatId);
    final batch = firestore.batch();

    final messageId = writeTextMessage(
      batch,
      chatId,
      senderUid: senderUid,
      senderRole: senderRole,
      text: trimmed,
      replyTo: replyTo,
    );
    writeChatDocument(
      batch,
      chatId: chatId,
      chatExists: exists,
      identity: identity,
      lastMessageText: trimmed,
      senderRole: senderRole,
    );

    await batch.commit();

    _notifyBoth(chatId: chatId, messageId: messageId);
  }

  /// Posts the project card and its accompanying line of text.
  ///
  /// Both go in ONE batch so the student can never end up with a card and no
  /// text (or the other way round).
  /// Posts the project card the "Buy" and "Message" buttons lead to.
  ///
  /// Returns the new message's document id, which the caller needs in order to
  /// ask the backend for the automatic reply.
  Future<String> sendProjectMessage({
    required String chatId,
    required String senderUid,
    required String senderRole,
    required ChatProjectRef project,
    required String text,
    required ChatIdentity identity,
  }) async {
    final trimmed = text.trim();
    final exists = await chatExists(chatId);
    final batch = firestore.batch();

    final messageRef = _messages(chatId).doc();
    batch.set(messageRef, <String, dynamic>{
      'senderUid': senderUid,
      'senderRole': senderRole,
      'type': 'project',
      'text': trimmed,
      'project': project.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'readByOther': false,
    });
    writeChatDocument(
      batch,
      chatId: chatId,
      chatExists: exists,
      identity: identity,
      lastMessageText: trimmed.isEmpty ? 'Project: ${project.title}' : trimmed,
      senderRole: senderRole,
      lastProject: project,
    );

    // Committed BEFORE anything else happens, so the automatic reply is only
    // ever requested for a message that is durably stored. If this commit
    // throws, nothing downstream runs.
    await batch.commit();

    // This is the `openProjectChat` card, which is the one message a student
    // sends that the owner is genuinely waiting for.
    _notifyBoth(chatId: chatId, messageId: messageRef.id);

    // Ask the BACKEND for the automatic "Pay to Claim" reply.
    //
    // Deliberately fired after the commit and deliberately NOT awaited: the
    // student's message is already safe, and a slow or failing payment service
    // must never delay or fail the send. The backend collapses every duplicate
    // call for the same project into a single reply, so the several ways this
    // can be triggered more than once (retry, second device, app restart) are
    // all safe.
    if (senderRole == 'student' && project.id.isNotEmpty) {
      unawaited(
        requestAutoReply(
          chatId: chatId,
          messageId: messageRef.id,
          projectId: project.id,
        ),
      );
    }

    return messageRef.id;
  }

  /// Posts a request summary card into a caller-owned batch.
  ///
  /// The request submit flow creates the request document and this message in
  /// the same batch, so a submitted request and its chat message can never
  /// disagree.
  void writeRequestMessage(
    WriteBatch batch,
    String chatId, {
    required String senderUid,
    required ChatRequestRef request,
  }) {
    batch.set(_messages(chatId).doc(), <String, dynamic>{
      'senderUid': senderUid,
      'senderRole': 'student',
      'type': 'request',
      'text': 'Request: ${request.title}',
      'request': request.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'readByOther': false,
    });
  }

  /// Marks the OTHER side's unread messages as read and resets this side's
  /// counter. One batch, equality filters only, capped at 50 documents.
  ///
  /// [myRole] is the role of the caller: 'student' or 'owner'.
  Future<void> markOtherSideRead({
    required String chatId,
    required String myRole,
  }) async {
    final myCounter = myRole == 'student'
        ? 'unreadForStudent'
        : 'unreadForOwner';

    // Nothing to do: the counter is already zero, so skip the write entirely
    // instead of paying for an empty batch.
    final chat = await _chatRef(chatId).get();
    if (!chat.exists) return;
    final unread = (chat.data()?[myCounter] as num?)?.toInt() ?? 0;
    if (unread == 0) return;

    final snapshot = await _messages(chatId)
        .where('readByOther', isEqualTo: false)
        .where(
          'senderRole',
          isEqualTo: myRole == 'student' ? 'owner' : 'student',
        )
        .limit(pageSize)
        .get();

    final batch = firestore.batch();
    batch.set(_chatRef(chatId), <String, Object?>{
      myCounter: 0,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    for (final doc in snapshot.docs) {
      batch.update(doc.reference, {'readByOther': true});
    }
    await batch.commit();
  }
}
