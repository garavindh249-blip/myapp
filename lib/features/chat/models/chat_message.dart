import 'package:cloud_firestore/cloud_firestore.dart';

import 'chat_summary.dart';

/// Display label for a server-written automatic message.
///
/// PRESENTATION ONLY. The stored sender identity is still `senderRole:
/// 'system'` written by the `project-auto-reply` Edge Function; this string is
/// never persisted and never sent anywhere. It exists so the purchase card and
/// every other place that names the sender (inbox preview, reply quote) agree
/// on one label, which the product now requires to read "Admin".
String kSystemSenderLabel = 'Admin';

/// A Telegram-hosted attachment on a chat message.
///
/// `fileId` and `thumbFileId` are Telegram file ids, not URLs: bytes are always
/// fetched through the `telegram-file` Edge Function so the bot token is never
/// exposed to the client.
class ChatMediaRef {
  final String fileId;

  /// Small preview of [fileId]. Only images upload a second variant.
  final String? thumbFileId;

  final String fileName;
  final String mime;

  /// Byte size, always between 1 and 20 MB (enforced on device, in the Edge
  /// Function and again by the Firestore rules).
  final int size;

  /// Voice notes always have one. Video is usually unknown before upload.
  final int? durationMs;

  const ChatMediaRef({
    required this.fileId,
    required this.fileName,
    required this.mime,
    required this.size,
    this.thumbFileId,
    this.durationMs,
  });

  factory ChatMediaRef.fromFirestore(Map<String, dynamic> data) {
    return ChatMediaRef(
      fileId: data['fileId'] as String? ?? '',
      fileName: data['fileName'] as String? ?? '',
      mime: data['mime'] as String? ?? '',
      size: (data['size'] as num?)?.toInt() ?? 0,
      thumbFileId: data['thumbFileId'] as String?,
      durationMs: (data['durationMs'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'fileId': fileId,
    'fileName': fileName,
    'mime': mime,
    'size': size,
    if (thumbFileId != null) 'thumbFileId': thumbFileId,
    if (durationMs != null) 'durationMs': durationMs,
  };

  bool get hasThumb => (thumbFileId ?? '').isNotEmpty;

  bool get isImage => mime.startsWith('image/');
  bool get isVideo => mime.startsWith('video/');
  bool get isAudio => mime.startsWith('audio/');
}

/// Hard cap shared by the picker, the recorder and the Edge Function: the
/// Telegram `getFile` download limit.
const int kMaxChatMediaBytes = 20 * 1024 * 1024;

String kChatFileTooLargeMessage =
    'This file is too big. The limit is 20 MB. Please share a Google Drive or '
    'other link in the chat instead.';

/// Human-readable byte count ("1.4 MB").
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  final mb = bytes / (1024 * 1024);
  if (mb < 10) return '${mb.toStringAsFixed(1)} MB';
  return '${mb.toStringAsFixed(0)} MB';
}

enum ChatMessageType {
  text,
  project,
  request,
  image,
  voice,
  video,
  file,

  /// An automatic, server-written message.
  ///
  /// Currently only one: the "Thank you for your interest! ... complete the
  /// payment below." reply, created by the `project-auto-reply` Edge Function.
  ///
  /// IMPORTANT: a client CANNOT create one. The Firestore create rule accepts
  /// only `senderRole` 'student' from a student and 'owner' from the seller, and
  /// a message of this type is always written with `senderRole: 'system'` by the
  /// service account, which bypasses the rules entirely. So the type is
  /// unreachable from any client SDK — see the matching comment in
  /// `firestore.rules`.
  system;

  static ChatMessageType parse(String? raw) {
    return ChatMessageType.values.firstWhere(
      (t) => t.name == raw,
      orElse: () => ChatMessageType.text,
    );
  }

  /// True for the four attachment types.
  bool get isMedia =>
      this == image || this == voice || this == video || this == file;

  /// True for the server-written automatic messages.
  bool get isSystem => this == ChatMessageType.system;

  /// Plain-text summary written to `chats.lastMessageText` and shown in the
  /// inbox preview. No emoji: the inbox row already renders it as text.
  String summaryFor(ChatMediaRef media) {
    switch (this) {
      case ChatMessageType.image:
        return 'Photo';
      case ChatMessageType.voice:
        return 'Voice message';
      case ChatMessageType.video:
        return 'Video';
      case ChatMessageType.file:
        return 'File: ${media.fileName}';
      case ChatMessageType.text:
      case ChatMessageType.project:
      case ChatMessageType.request:
        return '';
      case ChatMessageType.system:
        return kSystemSenderLabel;
    }
  }
}

/// Lifecycle of an optimistically-sent message that is not yet in Firestore.
enum PendingState { sending, failed }

/// Everything needed to (re)run one media upload, held only in memory.
///
/// Kept out of the message document on purpose: [ChatMediaRef] exists only
/// AFTER Telegram has accepted the bytes.
class PendingMedia {
  /// Local path on mobile, or a blob: URL on web, for the picked file.
  final String source;

  final String fileName;

  /// Set for images: the bytes are already resized, so the thumbnail is
  /// produced from them and does not need the original.
  final List<int>? imageBytes;

  /// Set for voice notes.
  final int? durationMs;

  const PendingMedia({
    required this.source,
    required this.fileName,
    this.imageBytes,
    this.durationMs,
  });
}

/// A row in the chat list. Either a real Firestore document, or an optimistic
/// local copy that shows a clock / retry until the server snapshot replaces it.
class ChatMessage {
  /// Firestore document id, or a negative temporary id for optimistic rows.
  final String id;
  final String senderUid;
  final String senderRole;
  final ChatMessageType type;
  final String text;
  final ChatProjectRef? project;
  final ChatRequestRef? request;
  final ChatMediaRef? media;
  final DateTime createdAt;
  final bool readByOther;
  final PendingState? pending;

  /// The message this one replies to, or null for an ordinary message.
  ///
  /// Optional on the wire: a document written before replies existed simply has
  /// no `replyTo` key and parses as null. No migration is needed.
  final ChatReplyRef? replyTo;

  /// 0..1 upload progress for a pending media message. NEVER written to
  /// Firestore; it only drives the progress bar on the optimistic bubble.
  final double? uploadProgress;

  /// The project this message concerns, for an automatic reply.
  ///
  /// A [ChatMessageType.system] message carries this so the "Pay to Claim"
  /// button beneath it knows WHICH project to charge for. A normal student
  /// message instead carries the project in [project], which is a full
  /// [ChatProjectRef]; the system message needs only the id.
  final String? projectId;

  bool get isPending => pending != null;

  /// True for a server-written automatic message.
  bool get isSystemMessage => type.isSystem || senderRole == 'system';

  /// Local preview bytes for a photo the user just picked, shown while the
  /// upload runs so the bubble is not an empty grey box. Never persisted.
  final List<int>? localPreview;

  /// Set on a failed media message so Retry can re-run the exact same upload.
  final PendingMedia? retryPayload;

  ChatMessage({
    required this.id,
    required this.senderUid,
    required this.senderRole,
    required this.type,
    required this.text,
    required this.createdAt,
    this.project,
    this.request,
    this.media,
    this.readByOther = false,
    this.pending,
    this.replyTo,
    this.uploadProgress,
    this.localPreview,
    this.retryPayload,
    this.projectId,
  });

  /// One line of text describing this message, used as the quote preview in a
  /// reply. Reuses the existing [ChatMessageType.summaryFor] vocabulary so a
  /// photo reply reads "Photo" instead of an empty bubble.
  ///
  /// Never returns an empty string for a type that has a sensible label; an
  /// empty result means "the original had no renderable content".
  String get replyPreviewText {
    switch (type) {
      case ChatMessageType.text:
        return text;
      case ChatMessageType.project:
        return project == null ? '' : 'Project: ${project!.title}';
      case ChatMessageType.request:
        return request == null ? '' : 'Request: ${request!.title}';
      case ChatMessageType.image:
      case ChatMessageType.voice:
      case ChatMessageType.video:
      case ChatMessageType.file:
        final m = media;
        return m == null ? '' : type.summaryFor(m);
      case ChatMessageType.system:
        return kSystemSenderLabel;
    }
  }

  /// Builds the reply reference this message would store, clamped by
  /// [ChatReplyRef.create]. An optimistic message has a temporary negative id
  /// that is meaningless on the server, so it is stored empty.
  ChatReplyRef toReplyRef() {
    return ChatReplyRef.create(
      messageId: isPending ? '' : id,
      senderUid: senderUid,
      senderRole: senderRole,
      preview: replyPreviewText,
      type: type.name,
    );
  }

  factory ChatMessage.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? {};
    return ChatMessage(
      id: doc.id,
      senderUid: data['senderUid'] as String? ?? '',
      senderRole: data['senderRole'] as String? ?? 'student',
      type: ChatMessageType.parse(data['type'] as String?),
      text: data['text'] as String? ?? '',
      project: data['project'] == null
          ? null
          : ChatProjectRef.fromFirestore(
              data['project'] as Map<String, dynamic>,
            ),
      request: data['request'] == null
          ? null
          : ChatRequestRef.fromFirestore(
              data['request'] as Map<String, dynamic>,
            ),
      media: data['media'] == null
          ? null
          : ChatMediaRef.fromFirestore(data['media'] as Map<String, dynamic>),
      // `replyTo` is optional and client-written, so the cast is checked: a
      // malformed value must degrade to "not a reply", never throw and take the
      // whole conversation down with it.
      replyTo: data['replyTo'] is Map
          ? ChatReplyRef.fromFirestore(
              Map<String, dynamic>.from(data['replyTo'] as Map),
            )
          : null,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      readByOther: data['readByOther'] as bool? ?? false,
      projectId: data['projectId'] as String?,
    );
  }

  /// Map written to Firestore. Local-only fields ([uploadProgress],
  /// [localPreview], [retryPayload]) are deliberately absent.
  Map<String, dynamic> toFirestore() {
    return {
      'senderUid': senderUid,
      'senderRole': senderRole,
      'type': type.name,
      'text': text,
      if (project != null) 'project': project!.toFirestore(),
      if (request != null) 'request': request!.toFirestore(),
      if (media != null) 'media': media!.toFirestore(),
      if (replyTo != null) 'replyTo': replyTo!.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'readByOther': false,
    };
  }

  ChatMessage copyWith({
    PendingState? pending,
    double? uploadProgress,
    List<int>? localPreview,
    PendingMedia? retryPayload,
    bool clearRetryPayload = false,
    ChatReplyRef? replyTo,
    bool clearReplyTo = false,
  }) {
    return ChatMessage(
      id: id,
      senderUid: senderUid,
      senderRole: senderRole,
      type: type,
      text: text,
      project: project,
      request: request,
      media: media,
      createdAt: createdAt,
      readByOther: readByOther,
      pending: pending ?? this.pending,
      // The explicit `clearReplyTo` flag mirrors `clearRetryPayload`: without
      // it, copyWith could never actually REMOVE a value, only replace one.
      replyTo: clearReplyTo ? null : (replyTo ?? this.replyTo),
      uploadProgress: uploadProgress ?? this.uploadProgress,
      localPreview: localPreview ?? this.localPreview,
      retryPayload: clearRetryPayload
          ? null
          : (retryPayload ?? this.retryPayload),
    );
  }
}
