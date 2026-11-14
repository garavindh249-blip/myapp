import 'package:cloud_firestore/cloud_firestore.dart';

/// Small reference to a project, stored on a chat message and on the chat
/// document. Enough to render a card without loading the whole [Project].
class ChatProjectRef {
  final String id;
  final String title;
  final int price;

  /// Telegram thumb file id, rendered by the existing ProjectImageWidget.
  final String thumbFileId;

  const ChatProjectRef({
    required this.id,
    required this.title,
    required this.price,
    this.thumbFileId = '',
  });

  factory ChatProjectRef.fromFirestore(Map<String, dynamic> data) {
    return ChatProjectRef(
      id: data['id'] as String? ?? '',
      title: data['title'] as String? ?? '',
      price: (data['price'] as num?)?.toInt() ?? 0,
      thumbFileId: data['thumbFileId'] as String? ?? '',
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'title': title,
    'price': price,
    'thumbFileId': thumbFileId,
  };
}

/// Summary of a request, frozen at the moment the student submitted it.
///
/// `status` is intentionally NOT stored: the chat card is a snapshot and a
/// stale status chip is worse than no status at all.
class ChatRequestRef {
  final String id;
  final String title;
  final String college;
  final Timestamp finalSubmissionDate;

  ChatRequestRef({
    required this.id,
    required this.title,
    required this.college,
    required this.finalSubmissionDate,
  });

  factory ChatRequestRef.fromFirestore(Map<String, dynamic> data) {
    return ChatRequestRef(
      id: data['id'] as String? ?? '',
      title: data['title'] as String? ?? '',
      college: data['college'] as String? ?? '',
      finalSubmissionDate:
          data['finalSubmissionDate'] as Timestamp? ?? Timestamp.now(),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'title': title,
    'college': college,
    'finalSubmissionDate': finalSubmissionDate,
  };
}

/// Longest preview ever stored in a [ChatReplyRef], in characters.
///
/// A quote is decoration, not content: it is truncated on the way IN so the
/// stored document stays small and the composer can never be flooded.
const int kChatReplyPreviewMaxChars = 120;

/// The message one chat message replies to, frozen at the moment it was sent.
///
/// Deliberately self-contained: the original may be deleted, and a reply must
/// still render, so nothing here is resolved with a second read. That also
/// makes replies free — no extra query, no join, no dangling reference.
///
/// SECURITY: [senderRole] is a client-supplied string and must never be used to
/// decide what NAME is shown. Callers resolve the display label from the
/// viewer's own role and the known counterpart, so the worst a forged value can
/// do is make a message look like the viewer's own — it can never impersonate
/// the other side.
class ChatReplyRef {
  /// Firestore document id of the original.
  ///
  /// Empty when the reply targets an optimistic bubble: a pending message has a
  /// negative temporary id that means nothing on the server. Same convention as
  /// `ChatProjectRef.thumbFileId`, which also defaults to `''`.
  final String messageId;

  /// Firestore uid of the original sender.
  final String senderUid;

  /// 'student' or 'owner'. Advisory only — see the class doc.
  final String senderRole;

  /// Bounded one-line preview of the original. Rendered as plain text only.
  final String preview;

  /// `ChatMessageType.name` of the original, so the UI can style the quote for
  /// an image / voice / project card without loading the original.
  final String type;

  const ChatReplyRef({
    required this.messageId,
    required this.senderUid,
    required this.senderRole,
    required this.preview,
    required this.type,
  });

  /// Builds a ref, clamping [preview] so no caller can store an unbounded
  /// string. This is the ONLY constructor a reply should use.
  factory ChatReplyRef.create({
    required String messageId,
    required String senderUid,
    required String senderRole,
    required String preview,
    required String type,
  }) {
    final trimmed = preview.replaceAll(RegExp(r'\s+'), ' ').trim();
    return ChatReplyRef(
      messageId: messageId,
      senderUid: senderUid,
      senderRole: senderRole,
      preview: trimmed.length <= kChatReplyPreviewMaxChars
          ? trimmed
          : trimmed.substring(0, kChatReplyPreviewMaxChars),
      type: type,
    );
  }

  /// Every field is optional and defensively cast: `replyTo` is written by the
  /// client, so a malformed or hand-edited document must never crash the chat
  /// screen. Unknown or missing keys become empty strings.
  factory ChatReplyRef.fromFirestore(Map<String, dynamic> data) {
    final id = data['messageId'];
    final uid = data['senderUid'];
    final role = data['senderRole'];
    final preview = data['preview'];
    final type = data['type'];
    return ChatReplyRef(
      messageId: id is String ? id : '',
      senderUid: uid is String ? uid : '',
      senderRole: role is String ? role : '',
      preview: preview is String ? preview : '',
      type: type is String ? type : '',
    );
  }

  Map<String, dynamic> toFirestore() => {
    'messageId': messageId,
    'senderUid': senderUid,
    'senderRole': senderRole,
    'preview': preview,
    'type': type,
  };
}

/// chats/{chatId} — chatId is always the student's uid.
class ChatSummary {
  final String id;
  final String studentUid;
  final String studentName;
  final String college;
  final String department;
  final String? photoUrl;
  final String lastMessageText;
  final DateTime? lastMessageAt;
  final String? lastSenderRole;
  final ChatProjectRef? lastProject;
  final int unreadForOwner;
  final int unreadForStudent;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ChatSummary({
    required this.id,
    required this.studentUid,
    required this.studentName,
    required this.college,
    required this.department,
    this.photoUrl,
    this.lastMessageText = '',
    this.lastMessageAt,
    this.lastSenderRole,
    this.lastProject,
    this.unreadForOwner = 0,
    this.unreadForStudent = 0,
    this.createdAt,
    this.updatedAt,
  });

  factory ChatSummary.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? {};
    return ChatSummary(
      id: doc.id,
      studentUid: data['studentUid'] as String? ?? doc.id,
      studentName: data['studentName'] as String? ?? '',
      college: data['college'] as String? ?? '',
      department: data['department'] as String? ?? '',
      photoUrl: data['photoUrl'] as String?,
      lastMessageText: data['lastMessageText'] as String? ?? '',
      lastMessageAt: (data['lastMessageAt'] as Timestamp?)?.toDate(),
      lastSenderRole: data['lastSenderRole'] as String?,
      lastProject: data['lastProject'] == null
          ? null
          : ChatProjectRef.fromFirestore(
              data['lastProject'] as Map<String, dynamic>,
            ),
      unreadForOwner: (data['unreadForOwner'] as num?)?.toInt() ?? 0,
      unreadForStudent: (data['unreadForStudent'] as num?)?.toInt() ?? 0,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
