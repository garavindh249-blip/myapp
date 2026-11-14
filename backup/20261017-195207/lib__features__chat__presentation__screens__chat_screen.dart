import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../collection/models/project.dart';
import '../../../collection/repository/image_pipeline.dart';
import '../../../payments/data/payment_api.dart' show requestAutoReply;
import '../../data/chat_media_picker.dart';
import '../../data/media_api.dart';
import '../../data/media_upload_service.dart';
import '../../data/voice_recorder.dart';
import '../../models/chat_message.dart';
import '../../models/chat_summary.dart';
import '../../providers/chat_providers.dart';
import '../../utils/chat_time.dart';
import '../widgets/chat_attach_sheet.dart';
import '../widgets/chat_header.dart';
import '../widgets/chat_input_bar.dart';
import '../widgets/day_separator.dart';
import '../widgets/message_bubble.dart';
import '../widgets/owner_student_banner.dart';
import 'image_viewer_screen.dart';
import 'shared_media_screen.dart';
import 'video_viewer_screen.dart';

/// Why the student opened the chat. Changes only the one line of text that is
/// pre-filled into the composer as a DRAFT.
enum ProjectChatIntent {
  /// Plain "Message" button.
  message,

  /// "Buy" button on the collection card.
  buy,
}

/// The one line of text a project entry point pre-fills into the composer.
///
/// Public so it can be asserted in a test without booting Firebase.
String projectIntentText(ProjectChatIntent intent, Project project) {
  return switch (intent) {
    ProjectChatIntent.buy => "Hi, I want this project: ${project.title}.",
    ProjectChatIntent.message =>
      "Hi, I'm interested in the ${project.title} project.",
  };
}

/// Typed payload handed to the chat route when a project button is tapped.
///
/// This carries ONLY the text to pre-fill. It is deliberately a distinct type
/// rather than a bare String: the router pattern-matches on it, so an
/// unrelated `push('/chat/...', extra: something)` can never be mistaken for a
/// draft, and nothing here can be mistaken for a stored message.
@immutable
class ProjectChatDraft {
  final String text;

  /// The project this conversation is about.
  ///
  /// Carried across the navigation boundary so the FIRST message the student
  /// actually sends can be a project message. That matters for the payment
  /// flow: a project message is what the backend keys the automatic
  /// "Pay to Claim" reply on, and it is what makes the conversation about a
  /// specific project rather than a generic greeting.
  ///
  /// Still only a DRAFT — nothing is written until the student presses Send.
  final ChatProjectRef project;

  /// When true, the chat scrolls to and highlights this project's payment card
  /// as soon as it is on screen.
  ///
  /// Set for the BUY intent only. The automatic reply is written once per
  /// project (a deterministic backend id), so a second Buy does not create a
  /// new card — this is what makes that single existing card reappear instead
  /// of leaving the student at the bottom of the conversation wondering where
  /// the payment prompt went.
  final bool focusProjectCard;

  const ProjectChatDraft(
    this.text,
    this.project, {
    this.focusProjectCard = false,
  });
}

/// Single hook for opening project chat.
///
/// Every "Message" / "Buy" button in the app calls this one function:
///
///  * Student -> opens THEIR single chat with the intent line pre-filled as an
///    editable DRAFT.
///  * Owner   -> owns no chats of their own; they are told to use the inbox.
///
/// For BUY intent specifically: immediately triggers the purchase flow by
/// requesting the automatic "Pay to Claim" reply, so the ZIP card appears
/// without requiring the student to send a message first.
///
/// OPENING A CHAT FROM "MESSAGE" MUST NEVER WRITE ANYTHING.
///
/// This function used to `unawaited`-fire `sendProject`, which wrote a project
/// card plus a line of text to Firestore and pushed two notifications to the
/// owner the moment a button was tapped. That was fixed. The Buy flow now
/// requests only the automatic system reply (which is owner-facing context),
/// never a student message.
void openProjectChat(
  BuildContext context,
  WidgetRef ref,
  Project project, {
  ProjectChatIntent intent = ProjectChatIntent.message,
}) {
  final isOwner = ref.read(ownerStatusProvider);
  final uid = ref.read(currentUidProvider);

  if (uid == null) {
    _toast(context, 'You are not signed in.');
    return;
  }

  if (isOwner) {
    // Students message the owner here. The owner answers in their inbox, so no
    // chat document is created for the owner's own account.
    _toast(
      context,
      'Students message you here. Open the Messages tab to reply.',
    );
    return;
  }

  // DOUBLE-TAP GUARD.
  //
  // `context.push` is fire-and-forget, so without this a rapid double-tap
  // pushed the route twice: two stacked ChatScreens for the same chat, each
  // with its own live Firestore subscription and its own optimistic-message
  // list, and a shared repository-level pagination cursor that the two then
  // clobbered. The latch is keyed by the target chat so it covers every entry
  // point (Buy, Message, inbox row) without blocking a genuinely different
  // chat.
  if (_chatPushBlocked(uid)) return;

  // Named `projectRef` rather than `ref`: `ref` is the WidgetRef parameter of
  // this function, and shadowing it silently breaks every later `ref.read`.
  final projectRef = ChatProjectRef(
    id: project.id,
    title: project.title,
    price: project.price,
    thumbFileId:
        project.coverImage?.thumbFileId ?? project.coverImage?.fileId ?? '',
  );

  // For BUY intent: immediately trigger the purchase flow so the "Pay to Claim"
  // card appears without requiring a message send. This is fire-and-forget and
  // happens AFTER the navigation, so a failure here never blocks the chat from
  // opening.
  if (intent == ProjectChatIntent.buy) {
    // Request the automatic reply using a synthetic message context. The backend
    // accepts this for Buy flows specifically.
    Future.microtask(() async {
      try {
        debugPrint('[BUY] Requesting auto-reply for project: ${project.id}');
        debugPrint('[BUY] chatId: $uid');
        debugPrint('[BUY] messageId: buy_${project.id}');
        await requestAutoReply(
          chatId: uid,
          messageId:
              'buy_${project.id}', // Synthetic ID for Buy-triggered replies
          projectId: project.id,
        );
        debugPrint('[BUY] Auto-reply request completed successfully');
      } catch (e) {
        // Swallowed on purpose: the chat opened successfully, and showing an
        // error here would suggest the navigation itself failed.
        debugPrint('[BUY] Auto-reply request failed: $e');
      }
    });
  }

  // chatId IS the student's uid, so there is exactly one conversation per
  // student and pushing it again always REOPENS it. A conversation is never
  // duplicated here, and none is created empty: the first message the user
  // actually sends creates it through the normal repository flow.
  context.push(
    '/chat/$uid',
    extra: ProjectChatDraft(
      projectIntentText(intent, project),
      projectRef,
      focusProjectCard: intent == ProjectChatIntent.buy,
    ),
  );
}

/// Minimum gap between two pushes to the SAME chat route from one tap burst.
const Duration _chatPushLatch = Duration(milliseconds: 600);

/// Last push time for each chat route. Module scope because the push helpers
/// are free functions (by design — they are the single entry point every
/// project button and inbox row calls), so there is no State object to hang the
/// guard on. A plain Dart variable, not provider state: this is a UI debounce,
/// not application state.
final Map<String, DateTime> _lastChatPushAt = {};

/// True when a push to [chatId] must be skipped because an identical push
/// happened within [_chatPushLatch]. Applies to Buy, Message, the Messages tab
/// and the owner inbox alike, so a double tap can never stack two ChatScreens.
bool _chatPushBlocked(String chatId) {
  final now = DateTime.now();
  final last = _lastChatPushAt[chatId];
  if (last != null && now.difference(last) < _chatPushLatch) return true;
  _lastChatPushAt[chatId] = now;
  return false;
}

/// Opens a chat without posting anything (Messages tab, "Open chat" button).
void openChat(BuildContext context, String chatId) {
  if (_chatPushBlocked(chatId)) return;
  context.push('/chat/$chatId');
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// One file waiting to be uploaded, with everything a retry needs.
///
/// Lives at library level (Dart has no nested classes) and is private to the
/// chat feature: it is never persisted, only held in memory while the upload
/// and the Firestore write are in flight.
class _QueuedMedia {
  final ChatMessageType type;
  final String fileName;
  final Uint8List bytes;
  final int? durationMs;

  /// Set once the image has been resized, so a retry does not redo the work.
  Uint8List? resizedFull;
  Uint8List? resizedThumb;

  /// Set once Telegram accepted the bytes, so a retry that only failed on the
  /// Firestore write does NOT upload everything again.
  ChatMediaRef? uploaded;

  _QueuedMedia({
    required this.type,
    required this.fileName,
    required this.bytes,
    this.durationMs,
  });

  factory _QueuedMedia.fromAttachment(ChatAttachment attachment) {
    final name = attachment.name.toLowerCase();
    final ChatMessageType type;

    if (name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        name.endsWith('.png') ||
        name.endsWith('.webp')) {
      type = ChatMessageType.image;
    } else if (name.endsWith('.mp4') ||
        name.endsWith('.mov') ||
        name.endsWith('.webm')) {
      type = ChatMessageType.video;
    } else {
      type = ChatMessageType.file;
    }

    return _QueuedMedia(
      type: type,
      fileName: attachment.name.split('/').last,
      bytes: attachment.bytes,
    );
  }

  /// Uploads through `telegram-upload?purpose=chat`, reusing earlier work.
  Future<ChatMediaRef> upload(
    String chatId, {
    UploadProgress? onProgress,
  }) async {
    if (uploaded != null) return uploaded!;

    if (type == ChatMessageType.image) {
      resizedFull ??= await resizeAndCompressAsync(bytes, kChatImageOptions);
      resizedThumb ??= await resizeAndCompressAsync(
        resizedFull!,
        kChatThumbOptions,
      );

      uploaded = await uploadChatImage(
        chatId: chatId,
        full: resizedFull!,
        thumb: resizedThumb!,
        baseName: baseNameOf(fileName),
        onProgress: onProgress,
      );
      return uploaded!;
    }

    uploaded = await uploadChatFile(
      chatId: chatId,
      bytes: bytes,
      fileName: fileName,
      durationMs: durationMs,
      onProgress: onProgress,
    );
    return uploaded!;
  }
}

/// File name without its extension, safe for Telegram and Firestore.
String baseNameOf(String name) {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final safe = base.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  return safe.isEmpty ? 'file' : safe;
}

/// One conversation. [chatId] is always the student's uid.
class ChatScreen extends ConsumerStatefulWidget {
  final String chatId;

  /// false when embedded inside the Messages tab (no back arrow, no own Scaffold).
  final bool isRoot;

  /// Text pre-filled into the composer when a project button opened this chat.
  ///
  /// This is a LOCAL composer value, never a message. It is seeded once into
  /// the input bar's TextEditingController and sent only if the user presses
  /// Send. Null for every entry point that is not a project intent (Messages
  /// tab, notification tap, request success screen).
  final String? draftText;

  /// The project the draft text is about, when the chat was opened from a
  /// project button.
  ///
  /// Consumed by the FIRST send only: that message is sent as a project
  /// message, which is what the backend keys the automatic "Pay to Claim"
  /// reply on. Every later message in the conversation is ordinary text, so
  /// the student is not spammed with a fresh payment prompt per message.
  final ChatProjectRef? draftProject;

  /// Scroll to this project's payment card once it is on screen.
  ///
  /// Set on the BUY intent. The backend writes the automatic reply once per
  /// project, so a repeat Buy finds the existing card rather than a new one;
  /// focusing it is what makes that card reliably reappear.
  final bool focusProjectCard;

  const ChatScreen({
    super.key,
    required this.chatId,
    this.isRoot = false,
    this.draftText,
    this.draftProject,
    this.focusProjectCard = false,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _scrollController = ScrollController();

  /// History loaded with "load older", oldest first. Kept in the widget so it
  /// survives rebuilds without a provider round trip.
  final List<ChatMessage> _olderMessages = [];

  bool _hasOlder = true;
  bool _loadingOlder = false;

  /// True while the viewer's viewport is at the bottom of the conversation.
  bool _stickToBottom = true;

  /// Optimistic messages not yet confirmed by Firestore.
  final List<ChatMessage> _pending = [];
  int _nextTempId = -1;

  /// The project this chat was opened for, until the first message consumes it.
  ChatProjectRef? _draftProject;

  /// Ensures the project draft is spent exactly once, even if a failed send is
  /// retried. The retry path re-sends the same project message, and the backend
  /// collapses the duplicate automatic-reply request by itself.
  bool _draftProjectConsumed = false;

  /// The payment card to bring into view, when this chat was opened via Buy.
  ///
  /// Resolved from the widget, not from mutable state: the draft is cleared
  /// after the first send, but the intent to show the card must survive that.
  String? get _focusProjectId =>
      widget.focusProjectCard ? widget.draftProject?.id : null;

  /// Set once the payment card has been scrolled into view, so the viewport is
  /// not yanked again on every later rebuild.
  bool _focusedProjectCard = false;

  /// Marks the row of the payment card we want to scroll to.
  final _focusedCardKey = GlobalKey();

  /// At most this many uploads run at once. Batches are still written strictly
  /// in order afterwards, so the unread counter (old + 1) can never race.
  static const int _maxParallelUploads = 3;

  /// True while ANY upload or Firestore write is in flight, which greys out the
  /// input bar so a second send cannot interleave.
  bool get _busySending =>
      _pending.any((m) => m.isPending) || _uploadingCount > 0;
  int _uploadingCount = 0;

  // Voice recording state.
  final _recorder = VoiceRecorder();
  final _voiceTimer = VoiceTimer();
  bool _recording = false;
  bool _micBlocked = false;
  int _recordingMs = 0;

  // ---------------------------------------------------------------------
  // Reply selection (swipe right on a message)
  // ---------------------------------------------------------------------

  /// The message the next text message replies to, or null when not replying.
  ///
  /// Held here, in widget state, because a reply selection is a transient UI
  /// intent: it is not a message, it is never persisted, and it disappears
  /// with the screen.
  ChatMessage? _replyTo;

  /// Label shown in the composer's reply preview.
  ///
  /// Resolved HERE, from the viewer's own uid, rather than from
  /// `ChatReplyRef.senderRole` — that field is client-written and must never be
  /// trusted to decide whose name to display.
  String _replySenderLabel = '';

  /// Captures the message to reply to, plus the label to show for it.
  ///
  /// [chat] and [isOwner] come from the build that owns this row, so the label
  /// is correct even before the chat document has finished loading.
  void _selectReply(
    ChatMessage message, {
    ChatSummary? chat,
    required bool isOwner,
  }) {
    setState(() {
      _replyTo = message;
      _replySenderLabel = _senderLabelFor(
        message,
        chat: chat,
        isOwner: isOwner,
      );
    });
  }

  void _cancelReply() {
    setState(() {
      _replyTo = null;
      _replySenderLabel = '';
    });
  }

  /// "You" for the viewer's own message, otherwise the other side's name.
  String _senderLabelFor(
    ChatMessage message, {
    ChatSummary? chat,
    required bool isOwner,
  }) {
    final uid = ref.read(currentUidProvider);
    if (uid != null && message.senderUid == uid) return 'You';
    return _otherName(chat: chat, isOwner: isOwner);
  }

  @override
  void initState() {
    super.initState();
    _draftProject = widget.draftProject;
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _markRead();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _voiceTimer.dispose();
    _recorder.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;

    // Near the top -> load one page of older messages.
    if (position.pixels < 160) _loadOlder();

    // Remember whether the user is reading the newest messages. Only then does
    // a new message scroll the view; otherwise it would yank them away from the
    // history they just scrolled back to.
    _stickToBottom = position.pixels >= position.maxScrollExtent - 120;
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
  }

  /// Scrolls the Buy-intent payment card into view, once.
  ///
  /// Returns true when this call owns the viewport (whether or not it moved), so
  /// the caller skips its own scroll-to-bottom. The card may not be mounted yet
  /// — the backend writes the automatic reply asynchronously — in which case we
  /// keep the viewport at the bottom and try again on the next rebuild.
  bool _tryFocusProjectCard() {
    if (_focusedProjectCard) return false;
    if (_focusProjectId == null) return false;

    final cardContext = _focusedCardKey.currentContext;
    if (cardContext == null) {
      if (_stickToBottom) _scrollToBottom();
      return true;
    }

    _focusedProjectCard = true;
    Scrollable.ensureVisible(
      cardContext,
      // A little above centre, so the card and its Pay/Download button are both
      // comfortably on screen.
      alignment: 0.35,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
    return true;
  }

  /// STUDENT clears unreadForStudent, OWNER clears unreadForOwner.
  Future<void> _markRead() async {
    final chatId = widget.chatId;
    final role = ref.read(myChatRoleProvider);
    try {
      await ref
          .read(chatActionsProvider)
          .markRead(chatId: chatId, myRole: role);
    } catch (_) {
      // Read receipts are best effort; a failure here must never block chat.
    }
  }

  /// Loads one page of history above the current list. The repository owns the
  /// cursor, so the screen only decides WHEN to ask for it.
  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder) return;
    // Keep the viewport anchored while older messages are prepended.
    _stickToBottom = false;
    final repo = ref.read(chatRepositoryProvider);
    if (!repo.hasOlderMessages(widget.chatId)) {
      setState(() => _hasOlder = false);
      return;
    }

    _loadingOlder = true;
    try {
      final page = await repo.fetchOlderPage(widget.chatId);
      if (!mounted) return;
      setState(() {
        _olderMessages.insertAll(0, page);
        _hasOlder = repo.hasOlderMessages(widget.chatId);
      });
    } catch (_) {
      // Offline: the user can scroll back down and try again.
    } finally {
      _loadingOlder = false;
    }
  }

  /// Entry point for the composer's Send button.
  ///
  /// The reply selection is resolved HERE, so [_send] never has to guess.
  void _sendFromComposer(String text) {
    // The FIRST message after opening from a project button is sent as a
    // project message, so the conversation carries the project card and the
    // backend can key the automatic "Pay to Claim" reply on it. The draft is
    // consumed here and nowhere else, which is what guarantees the prompt
    // appears once per project rather than once per message.
    final draft = _draftProject;
    if (draft != null && _draftProjectConsumed == false) {
      _draftProjectConsumed = true;
      setState(() => _draftProject = null);
      _sendProjectDraft(draft, text);
      return;
    }
    _send(text, replyTo: _replyTo?.toReplyRef(), spendSelection: true);
  }

  /// Sends the opening project message and the automatic-reply trigger.
  Future<void> _sendProjectDraft(ChatProjectRef project, String text) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;

    final role = ref.read(myChatRoleProvider);
    final tempId = _nextTempId--;
    final optimistic = ChatMessage(
      id: '$tempId',
      senderUid: uid,
      senderRole: role,
      type: ChatMessageType.project,
      text: text,
      project: project,
      createdAt: DateTime.now(),
      pending: PendingState.sending,
    );
    setState(() => _pending.add(optimistic));

    try {
      // The repository commits first, then asks the backend for the automatic
      // reply. Neither of those failures is allowed to be reported as a failed
      // send: the message is already durable, and the reply has its own
      // idempotent trigger.
      await ref
          .read(chatActionsProvider)
          .sendProject(
            chatId: widget.chatId,
            senderUid: uid,
            senderRole: role,
            project: project,
            text: text,
          );
      if (!mounted) return;
      setState(() => _pending.removeWhere((m) => m.id == '$tempId'));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pending.removeWhere((m) => m.id == '$tempId');
        _pending.add(optimistic.copyWith(pending: PendingState.failed));
      });
      _toast(context, 'Message not sent. Tap the warning to retry.');
    }
  }

  /// Sends one text message.
  ///
  /// [replyTo] is the EXACT reference to store; null means "not a reply". There
  /// is deliberately no fallback to the live composer selection, because that
  /// would let a retry of an ordinary message silently pick up whatever the user
  /// happened to be swiping at that moment.
  ///
  /// [spendSelection] clears the composer's reply strip, and is true only when
  /// the send originated from the composer rather than from a retry.
  Future<void> _send(
    String text, {
    required ChatReplyRef? replyTo,
    required bool spendSelection,
  }) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;

    final role = ref.read(myChatRoleProvider);
    final tempId = _nextTempId--;
    final optimistic = ChatMessage(
      id: '$tempId',
      senderUid: uid,
      senderRole: role,
      type: ChatMessageType.text,
      text: text,
      createdAt: DateTime.now(),
      pending: PendingState.sending,
      replyTo: replyTo,
    );
    setState(() {
      _pending.add(optimistic);
      // The message now carries the reference, so a composer-sent selection is
      // spent. Cleared on BOTH outcomes, because a failure keeps the reference
      // on the failed pending bubble and retry reads it from there.
      if (spendSelection) {
        _replyTo = null;
        _replySenderLabel = '';
      }
    });

    try {
      await ref
          .read(chatActionsProvider)
          .sendText(
            chatId: widget.chatId,
            senderUid: uid,
            senderRole: role,
            text: text,
            replyTo: replyTo,
          );
      if (!mounted) return;
      // Firestore's snapshot replaces it; drop the optimistic copy.
      setState(() => _pending.removeWhere((m) => m.id == '$tempId'));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pending.removeWhere((m) => m.id == '$tempId');
        // copyWith keeps replyTo, so the failed bubble still shows its quote and
        // retry below re-sends it with the reference intact.
        _pending.add(optimistic.copyWith(pending: PendingState.failed));
      });
      _toast(context, 'Message not sent. Tap the warning to retry.');
    }
  }

  Future<void> _retry(ChatMessage failed) async {
    if (failed.type.isMedia) {
      await _retryMedia(failed);
      return;
    }
    setState(() {
      _pending.removeWhere((m) => m.text == failed.text && m.id == failed.id);
    });

    // A failed opening project message must stay a project message on retry,
    // or the automatic "Pay to Claim" reply would never be triggered. The
    // backend collapses the duplicate reply request, so retrying is safe.
    final project = failed.project;
    if (failed.type == ChatMessageType.project && project != null) {
      await _sendProjectDraft(project, failed.text);
      return;
    }

    // The failed message's OWN reference, passed straight through. A reply stays
    // a reply, and an ordinary message stays ordinary — a retry can never
    // attach, drop or borrow a reply selection.
    await _send(failed.text, replyTo: failed.replyTo, spendSelection: false);
  }

  // ---------------------------------------------------------------------
  // Media: pick, record, upload, send
  // ---------------------------------------------------------------------

  /// Caption typed before attaching an image, applied to the photo(s).
  String _pendingCaption = '';

  /// Original bytes per temp id, so Retry re-runs the same upload.
  final Map<String, _QueuedMedia> _queuedByTempId = {};

  Future<void> _openAttachSheet() async {
    if (_busySending) return;

    final picked = await showModalBottomSheet<List<ChatAttachment>>(
      context: context,
      showDragHandle: false,
      builder: (_) => const ChatAttachSheet(),
    );
    if (picked == null || picked.isEmpty || !mounted) return;

    // Every picked file keeps its own position, so the Firestore writes below
    // happen in exactly the order the user picked them.
    final queued = picked.map(_QueuedMedia.fromAttachment).toList();

    await _sendMediaBatch(queued);
  }

  /// Uploads up to [_maxParallelUploads] files at a time, then writes each
  /// Firestore message strictly one after another in pick order.
  ///
  /// The serial write is what keeps the `unreadForX + 1` rule safe: two
  /// concurrent increments on the same chat document would race, and the second
  /// one would be rejected (or silently lost).
  Future<void> _sendMediaBatch(List<_QueuedMedia> items) async {
    if (items.isEmpty) return;

    final uid = ref.read(currentUidProvider);
    if (uid == null) {
      _toast(context, 'You are not signed in.');
      return;
    }
    final role = ref.read(myChatRoleProvider);
    final caption = _pendingCaption;

    // One pending bubble per picked file, created up front so the user sees
    // everything they selected immediately.
    final tempIds = <String>[];
    for (final item in items) {
      final tempId = _addPendingBubble(
        type: item.type,
        text: item.type == ChatMessageType.image ? caption : '',
        localPreview: item.type == ChatMessageType.image ? item.bytes : null,
        fileName: item.fileName,
      );
      _queuedByTempId[tempId] = item;
      tempIds.add(tempId);
    }
    if (caption.isNotEmpty) _pendingCaption = '';

    // Phase 1: upload, at most three at a time.
    final mediaByTempId = <String, ChatMediaRef>{};
    for (var i = 0; i < tempIds.length; i += _maxParallelUploads) {
      final slice = tempIds.sublist(
        i,
        (i + _maxParallelUploads).clamp(0, tempIds.length),
      );
      setState(() => _uploadingCount += slice.length);

      await Future.wait(
        slice.map((tempId) async {
          final item = _queuedByTempId[tempId];
          if (item == null) return;
          try {
            final media = await item.upload(
              widget.chatId,
              onProgress: (fraction) =>
                  _updatePending(tempId, uploadProgress: fraction),
            );
            mediaByTempId[tempId] = media;
            _updatePending(tempId, uploadProgress: 1);
          } catch (e) {
            _reportMediaFailure(e);
            _failPending(tempId);
          }
        }),
      );

      if (mounted) setState(() => _uploadingCount -= slice.length);
      if (!mounted) return;
    }

    // Phase 2: one Firestore write at a time, in pick order.
    for (final tempId in tempIds) {
      final media = mediaByTempId[tempId];
      if (media == null) continue; // already marked failed
      final item = _queuedByTempId[tempId];
      if (item == null) continue;

      try {
        await ref
            .read(chatActionsProvider)
            .sendMedia(
              chatId: widget.chatId,
              senderUid: uid,
              senderRole: role,
              type: item.type,
              media: media,
              text: item.type == ChatMessageType.image ? caption : '',
            );
        _removePending(tempId);
      } catch (e) {
        _reportMediaFailure(e);
        // The upload succeeded, so the bytes are reusable: Retry only rewrites
        // the Firestore message instead of uploading everything again.
        _failPending(tempId, keepPayload: true);
      }
    }
  }

  /// Adds a pending bubble and returns its temp id.
  String _addPendingBubble({
    required ChatMessageType type,
    required String text,
    List<int>? localPreview,
    String? fileName,
  }) {
    final uid = ref.read(currentUidProvider) ?? '';
    final role = ref.read(myChatRoleProvider);
    final tempId = '${_nextTempId--}';

    setState(() {
      _pending.add(
        ChatMessage(
          id: tempId,
          senderUid: uid,
          senderRole: role,
          type: type,
          text: text,
          createdAt: DateTime.now(),
          pending: PendingState.sending,
          uploadProgress: 0,
          localPreview: localPreview,
          // The file name rides along in the EXISTING retry payload field. It is
          // already excluded from `toFirestore`, so this adds no new state to the
          // message document, yet it lets the pending bubble show "index-1.zip ·
          // Uploading…" instead of an anonymous placeholder. `source` is empty
          // because the bytes are held by `_QueuedMedia`, not by the message.
          retryPayload: fileName == null
              ? null
              : PendingMedia(source: '', fileName: fileName),
        ),
      );
    });
    return tempId;
  }

  void _updatePending(
    String tempId, {
    double? uploadProgress,
    PendingState? pending,
  }) {
    if (!mounted) return;
    setState(() {
      final index = _pending.indexWhere((m) => m.id == tempId);
      if (index < 0) return;
      final current = _pending[index];
      _pending[index] = current.copyWith(
        uploadProgress: uploadProgress,
        pending: pending,
      );
    });
  }

  /// Marks a pending bubble as failed so Retry/Cancel appear.
  ///
  /// [keepPayload] is for a failure that happened AFTER the upload succeeded
  /// (the Firestore write), where the bytes must be reused rather than re-sent.
  void _failPending(String tempId, {bool keepPayload = false}) {
    if (!mounted) return;
    if (keepPayload) {
      // The media is already on Telegram; keep it so retry is write-only.
      final queued = _queuedByTempId[tempId];
      if (queued?.uploaded != null && queued!.type.isMedia) {
        final index = _pending.indexWhere((m) => m.id == tempId);
        if (index >= 0) {
          setState(() {
            _pending[index] = _pending[index].copyWith(
              pending: PendingState.failed,
              uploadProgress: 1,
            );
          });
          return;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      final index = _pending.indexWhere((m) => m.id == tempId);
      if (index < 0) return;
      final current = _pending[index];
      _pending[index] = current.copyWith(
        pending: PendingState.failed,
        uploadProgress: 1,
      );
    });
  }

  void _removePending(String tempId) {
    if (!mounted) return;
    setState(() {
      _pending.removeWhere((m) => m.id == tempId);
      _queuedByTempId.remove(tempId);
    });
  }

  /// Re-runs one failed media message: upload only if it is not on Telegram yet,
  /// then write the Firestore message.
  Future<void> _retryMedia(ChatMessage failed) async {
    final queued = _queuedByTempId[failed.id];
    if (queued == null) {
      // Nothing left to re-upload (e.g. after a page reload): drop the ghost.
      _removePending(failed.id);
      return;
    }

    final uid = ref.read(currentUidProvider);
    if (uid == null) return;

    _updatePending(failed.id, uploadProgress: 0, pending: PendingState.sending);
    setState(() => _uploadingCount++);
    try {
      final media = await queued.upload(
        widget.chatId,
        onProgress: (f) => _updatePending(failed.id, uploadProgress: f),
      );
      await ref
          .read(chatActionsProvider)
          .sendMedia(
            chatId: widget.chatId,
            senderUid: uid,
            senderRole: ref.read(myChatRoleProvider),
            type: queued.type,
            media: media,
          );
      _removePending(failed.id);
    } catch (e) {
      _reportMediaFailure(e);
      _failPending(failed.id);
    } finally {
      if (mounted) setState(() => _uploadingCount--);
    }
  }

  void _cancelMedia(ChatMessage failed) {
    _removePending(failed.id);
  }

  void _reportMediaFailure(Object error) {
    final message = error is MediaException
        ? error.message
        : 'That file could not be sent.';
    _toast(context, message);
  }

  // ---------------------------------------------------------------------
  // Voice recording
  // ---------------------------------------------------------------------

  Future<void> _startRecording() async {
    if (_recording) return;
    try {
      await _recorder.start();
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recordingMs = 0;
        _micBlocked = false;
      });
      _voiceTimer.start((ms) {
        if (mounted) setState(() => _recordingMs = ms);
      });
    } on RecorderException catch (e) {
      if (e.failure == RecorderFailure.permissionDenied) {
        setState(() => _micBlocked = true);
        _toast(context, recorderFailureMessage(e.failure));
      } else {
        _toast(context, recorderFailureMessage(e.failure));
      }
    } catch (_) {
      _toast(context, 'The recording could not be started.');
    }
  }

  Future<void> _stopAndSendRecording() async {
    if (!_recording) return;
    final elapsed = _voiceTimer.elapsedMs;
    _voiceTimer.stop();

    try {
      final recording = await _recorder.stop(elapsed);
      if (!mounted) return;
      setState(() => _recording = false);

      // Very short notes are almost always a mis-tap.
      if (recording.durationMs < 700) {
        _toast(context, 'Hold the mic a little longer to record a message.');
        return;
      }

      // A voice note is a single file, so it goes through the same ordered path.
      await _sendMediaBatch([
        _QueuedMedia(
          type: ChatMessageType.voice,
          fileName: recording.fileName,
          bytes: await readPickedFile(recording.path),
          durationMs: recording.durationMs,
        ),
      ]);
    } on VoiceCancelled {
      // Cancel is a normal outcome, never an error toast.
      if (mounted) setState(() => _recording = false);
    } on RecorderException catch (e) {
      if (!mounted) return;
      setState(() => _recording = false);
      _toast(context, recorderFailureMessage(e.failure));
    }
  }

  Future<void> _cancelRecording() async {
    _voiceTimer.stop();
    await _recorder.cancel();
    if (!mounted) return;
    setState(() {
      _recording = false;
      _recordingMs = 0;
    });
  }

  // ---------------------------------------------------------------------
  // Viewers
  // ---------------------------------------------------------------------

  void _openMediaViewer(ChatMessage message) {
    final media = message.media;
    if (media == null || !mounted) return;

    if (message.type == ChatMessageType.video) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoViewerScreen(
            chatId: widget.chatId,
            media: media,
            caption: message.text,
          ),
        ),
      );
      return;
    }

    if (message.type == ChatMessageType.image) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ImageViewerScreen(
            chatId: widget.chatId,
            media: media,
            caption: message.text,
          ),
        ),
      );
    }
  }

  void _openSharedMedia(ChatSummary? chat) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SharedMediaScreen(chatId: widget.chatId, chat: chat),
      ),
    );
  }

  /// The other side's display name. Falls back to the generic labels used
  /// before the chat document loaded.
  String _otherName({ChatSummary? chat, required bool isOwner}) {
    if (!isOwner) return 'Project Support';
    return (chat?.studentName ?? '').isEmpty ? 'Student' : chat!.studentName;
  }

  @override
  Widget build(BuildContext context) {
    final chatAsync = ref.watch(chatProvider(widget.chatId));
    final messagesAsync = ref.watch(chatMessagesProvider(widget.chatId));
    final isOwner = ref.watch(ownerStatusProvider);
    final chat = chatAsync.valueOrNull;
    final live = messagesAsync.valueOrNull;

    // The banner's "asked about" line comes from the newest card message, so
    // it reflects what the student most recently asked rather than a value
    // that could be stale.
    ChatProjectRef? askedProject;
    ChatRequestRef? askedRequest;
    if (live != null) {
      for (final message in live.reversed) {
        if (message.request != null) {
          askedRequest = message.request;
          askedProject = null;
          break;
        }
        if (message.project != null) {
          askedProject = message.project;
          askedRequest = null;
          break;
        }
      }
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: _buildHeader(chat, isOwner),
      body: Column(
        children: [
          if (isOwner && chat != null)
            OwnerStudentBanner(
              chat: chat,
              lastProject: askedProject ?? chat.lastProject,
              lastRequest: askedRequest,
            ),
          Expanded(child: _buildBody(messagesAsync, chat, isOwner)),
          ChatInputBar(
            onSend: _sendFromComposer,
            onAttach: _openAttachSheet,
            onRecordStart: _startRecording,
            isRecording: _recording,
            recordingMs: _recordingMs,
            onRecordingCancel: _cancelRecording,
            onRecordingSend: _stopAndSendRecording,
            microphoneBlocked: _micBlocked && !_recording,
            inputEnabled: !_busySending && !_recording,
            // Seeding a TextEditingController is not sending: this is why
            // tapping Buy no longer posts anything.
            initialText: widget.draftText,
            replyTo: _replyTo,
            replySenderLabel: _replySenderLabel,
            onCancelReply: _cancelReply,
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildHeader(ChatSummary? chat, bool isOwner) {
    // Embedded in the Messages tab there is nothing to go back to, so only the
    // pushed route shows the back arrow.
    if (isOwner) {
      final name = (chat?.studentName ?? '').isEmpty
          ? 'Student'
          : chat!.studentName;
      return ChatHeader(
        title: name,
        subtitle: chat?.college ?? '',
        name: name,
        photoUrl: chat?.photoUrl,
        onBack: widget.isRoot ? null : () => context.pop(),
        onOpenSharedMedia: () => _openSharedMedia(chat),
      );
    }

    return ChatHeader(
      title: 'Project Support',
      subtitle: 'Ask about any project',
      name: 'Project Support',
      // Same rule as the owner branch above: only the pushed route (not the
      // Messages tab) shows a back arrow. Omitting this left every pushed
      // student chat with NO way back except the system Back gesture.
      onBack: widget.isRoot ? null : () => context.pop(),
      onOpenSharedMedia: () => _openSharedMedia(chat),
    );
  }

  Widget _buildBody(
    AsyncValue<List<ChatMessage>> messagesAsync,
    ChatSummary? chat,
    bool isOwner,
  ) {
    return messagesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => _ErrorState(
        message: 'Could not load this conversation.',
        onRetry: () => ref.invalidate(chatMessagesProvider(widget.chatId)),
      ),
      data: (live) {
        final all = [..._olderMessages, ...live, ..._pending];
        if (all.isEmpty) return const _EmptyState();

        // Newest at the bottom, with a day separator above each new day.
        final rows = <Widget>[];
        if (_loadingOlder) {
          rows.add(
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          );
        }
        DateTime? previousDay;
        final focusId = _focusProjectId;
        for (final message in all) {
          final day = DateTime(
            message.createdAt.toLocal().year,
            message.createdAt.toLocal().month,
            message.createdAt.toLocal().day,
          );
          if (previousDay == null || day != previousDay) {
            rows.add(
              DaySeparator(label: _dayLabel(message.createdAt.toLocal())),
            );
            previousDay = day;
          }
          // The payment card for the project this chat was opened for, while we
          // have not yet scrolled to it. Wrapped in a keyed subtree so the
          // post-frame callback can measure it.
          final isFocusTarget =
              !_focusedProjectCard &&
              focusId != null &&
              focusId.isNotEmpty &&
              message.type == ChatMessageType.system &&
              message.projectId == focusId;

          final bubble = MessageBubble(
            message: message,
            // Each side sees its own messages on the right.
            isMine: message.senderUid == ref.read(currentUidProvider),
            otherName: _otherName(chat: chat, isOwner: isOwner),
            otherAvatarUrl: chat?.photoUrl,
            chatId: widget.chatId,
            onOpenMedia: () => _openMediaViewer(message),
            // Swipe right to reply to this message.
            onReply: () => _selectReply(message, chat: chat, isOwner: isOwner),
            mySenderRole: ref.read(myChatRoleProvider),
            // The automatic reply needs to name the project and show its
            // price. `lastProject` is the conversation's current project
            // reference, which is exactly the one the reply was triggered
            // for. Display only — the payable amount is always recomputed
            // from the server-side project price.
            projectTitle: message.projectId != null
                ? (message.project?.title ?? chat?.lastProject?.title)
                : null,
            amountLabel: message.projectId != null && chat?.lastProject != null
                ? '₹${chat!.lastProject!.price}'
                : null,
            onRetry: message.pending == PendingState.failed
                ? () => _retry(message)
                : null,
            onCancel:
                message.pending == PendingState.failed && message.type.isMedia
                ? () => _cancelMedia(message)
                : null,
          );

          rows.add(
            isFocusTarget
                ? KeyedSubtree(key: _focusedCardKey, child: bubble)
                : bubble,
          );
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          // Bringing the Buy card into view takes precedence over following the
          // bottom; until it exists the viewport stays pinned to the bottom so
          // it comes into view the moment the backend writes it.
          if (_tryFocusProjectCard()) return;
          // Only follow the conversation when the viewer was already at the
          // bottom; loading older messages must not move the viewport.
          if (_stickToBottom) _scrollToBottom();
        });

        return ListView(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: rows,
        );
      },
    );
  }

  String _dayLabel(DateTime date) => ChatTime.daySeparator(date);
}

/// Empty conversation: prompt the student to start it.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(
                Icons.chat_bubble_outline,
                size: 40,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Say hi! Ask about any project',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Offline / permission failure with a retry button.
class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.cloud_off,
              size: 44,
              color: AppTheme.textSecondary,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
