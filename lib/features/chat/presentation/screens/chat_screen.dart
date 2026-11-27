import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../collection/models/project.dart';
import '../../../collection/repository/image_pipeline.dart';
import '../../../../core/auth/auth_guard.dart';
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

enum ProjectChatIntent { message, buy, runHelp }

String projectIntentText(ProjectChatIntent intent, Project project) {
  return switch (intent) {
    ProjectChatIntent.buy => "Hi, I want this project: ${project.title}.",
    // The plain 'Message' button on the detail screen uses this intent —
    // keep the original wording so existing students are not confused by a
    // sudden change in draft text.
    ProjectChatIntent.message =>
      "Hi, I'm interested in the ${project.title} project.",
    // Used only by the run-guide 'Stuck? Message us' button so it asks the
    // right question without reusing the generic interest phrase.
    ProjectChatIntent.runHelp =>
      'Hi, I need help running ${project.title}.',
  };
}

@immutable
class ProjectChatDraft {
  final String text;
  final ChatProjectRef project;
  final bool focusProjectCard;

  ProjectChatDraft(this.text, this.project, {this.focusProjectCard = false});
}

void openProjectChat(
  BuildContext context,
  WidgetRef ref,
  Project project, {
  ProjectChatIntent intent = ProjectChatIntent.message,
}) {
  final isOwner = ref.read(ownerStatusProvider);
  final uid = ref.read(currentUidProvider);

  if (isOwner) {
    _toast(
      context,
      'Students message you here. Open the Messages tab to reply.',
    );
    return;
  }

  final projectRef = ChatProjectRef(
    id: project.id,
    title: project.title,
    price: project.price,
    thumbFileId:
        project.coverImage?.thumbFileId ?? project.coverImage?.fileId ?? '',
  );

  // A guest may OPEN the conversation; only sending is protected. The composer
  // is seeded with the same project context a signed-in student would get, so
  // the message survives the login round trip unchanged.
  if (uid == null) {
    context.push(
      '/chat/guest',
      extra: ProjectChatDraft(
        projectIntentText(intent, project),
        projectRef,
        focusProjectCard: intent == ProjectChatIntent.buy,
      ),
    );
    return;
  }

  if (_chatPushBlocked(uid)) return;

  if (intent == ProjectChatIntent.buy) {
    Future.microtask(() async {
      try {
        await requestAutoReply(
          chatId: uid,
          messageId: 'buy_${project.id}',
          projectId: project.id,
        );
      } catch (e) {
        debugPrint('[BUY] Auto-reply request failed: $e');
      }
    });
  }

  context.push(
    '/chat/$uid',
    extra: ProjectChatDraft(
      projectIntentText(intent, project),
      projectRef,
      focusProjectCard: intent == ProjectChatIntent.buy,
    ),
  );
}

Duration _chatPushLatch = Duration(milliseconds: 600);
final Map<String, DateTime> _lastChatPushAt = {};

bool _chatPushBlocked(String chatId) {
  final now = DateTime.now();
  final last = _lastChatPushAt[chatId];
  if (last != null && now.difference(last) < _chatPushLatch) return true;
  _lastChatPushAt[chatId] = now;
  return false;
}

void openChat(BuildContext context, String chatId) {
  if (_chatPushBlocked(chatId)) return;
  context.push('/chat/$chatId');
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _QueuedMedia {
  final ChatMessageType type;
  final String fileName;
  final Uint8List bytes;
  final int? durationMs;

  Uint8List? resizedFull;
  Uint8List? resizedThumb;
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

String baseNameOf(String name) {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final safe = base.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  return safe.isEmpty ? 'file' : safe;
}

class ChatScreen extends ConsumerStatefulWidget {
  final String chatId;
  final bool isRoot;
  final String? draftText;
  final ChatProjectRef? draftProject;
  final bool focusProjectCard;

  /// Optional tab bar rendered at the bottom of the chat app bar when the
  /// screen is embedded inside the Messages hub.
  final PreferredSizeWidget? appBarBottom;

  ChatScreen({
    super.key,
    required this.chatId,
    this.isRoot = false,
    this.draftText,
    this.draftProject,
    this.focusProjectCard = false,
    this.appBarBottom,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _scrollController = ScrollController();
  final List<ChatMessage> _olderMessages = [];

  bool _hasOlder = true;
  bool _loadingOlder = false;
  bool _stickToBottom = true;

  final List<ChatMessage> _pending = [];
  int _nextTempId = -1;

  ChatProjectRef? _draftProject;
  bool _draftProjectConsumed = false;

  /// Guards the post-login send so it runs at most once even if several
  /// rebuilds race for the same pending action.
  bool _resumedPendingSend = false;

  String? get _focusProjectId =>
      widget.focusProjectCard ? widget.draftProject?.id : null;

  bool _focusedProjectCard = false;
  final _focusedCardKey = GlobalKey();
  int _blinkToken = 0;

  static const int _maxParallelUploads = 3;

  bool get _busySending =>
      _pending.any((m) => m.isPending) || _uploadingCount > 0;
  int _uploadingCount = 0;

  final _recorder = VoiceRecorder();
  final _voiceTimer = VoiceTimer();
  bool _recording = false;
  bool _micBlocked = false;
  int _recordingMs = 0;

  ChatMessage? _replyTo;
  String _replySenderLabel = '';

  static const Duration _optimisticMatchWindow = Duration(seconds: 60);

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
    if (position.pixels < 160) _loadOlder();
    _stickToBottom = position.pixels >= position.maxScrollExtent - 120;
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    final target = _scrollController.position.maxScrollExtent;
    _scrollController.animateTo(
      target,
      duration: Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  String? _amountLabelFor(ChatMessage message, ChatSummary? chat) {
    final own = message.project?.price;
    if (own != null && own > 0) return '₹$own';
    final fallback = chat?.lastProject?.price;
    if (fallback != null && fallback > 0) return '₹$fallback';
    return null;
  }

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
      alignment: 0.35,
      duration: Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    ).whenComplete(() {
      if (!mounted) return;
      setState(() => _blinkToken++);
      Future.delayed(Duration(milliseconds: 1200), () {
        if (mounted) setState(() => _blinkToken = 0);
      });
    });
    return true;
  }

  Future<void> _markRead() async {
    final chatId = widget.chatId;
    final role = ref.read(myChatRoleProvider);
    try {
      await ref
          .read(chatActionsProvider)
          .markRead(chatId: chatId, myRole: role);
    } catch (_) {}
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder) return;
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
    } finally {
      _loadingOlder = false;
    }
  }

  void _sendFromComposer(String text) {
    final replyRef = _replyTo?.toReplyRef();
    if (_replyTo != null || _replySenderLabel.isNotEmpty) {
      setState(() {
        _replyTo = null;
        _replySenderLabel = '';
      });
    }

    final draft = _draftProject;
    if (draft != null && _draftProjectConsumed == false) {
      _draftProjectConsumed = true;
      setState(() => _draftProject = null);
      _sendProjectDraft(draft, text);
      return;
    }
    _send(text, replyTo: replyRef);
  }

  /// A guest can type a full message; only tapping Send asks for an account.
  ///
  /// The text and the project context are placed in the pending action, so the
  /// real chat screen can send them exactly once after login. The composer does
  /// not clear here ([ChatInputBar.clearAfterSend] is false for guests), which
  /// is what keeps the message visible when the guest chooses "Maybe later"
  /// or backs out of the login screen.
  Future<void> _sendAsGuest(String text) async {
    final project = _draftProject;
    final extra = <String, dynamic>{'text': text};
    if (project != null) extra['project'] = project.toFirestore();

    await executeWithAuth(
      ref: ref,
      context: context,
      type: ProtectedActionType.sendMessage,
      entityId: project?.id,
      extra: extra,
      onAuthenticated: () {},
    );
  }

  /// Sends a message that was typed as a guest, now that auth has resolved.
  ///
  /// [takePendingAction] clears the action before the send starts, so a rebuild
  /// (or a second chat screen being mounted during navigation) cannot send it
  /// twice.
  void _schedulePendingSendResume() {
    if (_resumedPendingSend) return;
    final pending = ref.read(pendingActionProvider);
    if (pending == null || pending.type != ProtectedActionType.sendMessage) {
      return;
    }
    _resumedPendingSend = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The identity (profile) is what ChatActions stamps on a new chat
      // document. Wait for it so a resumed send cannot fail just because the
      // profile read arrived a few frames after the login navigation.
      for (var i = 0; i < 50; i++) {
        if (!mounted) return;
        if (ref.read(myChatIdentityProvider) != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!mounted) return;
      if (ref.read(myChatIdentityProvider) == null) {
        // Keep the pending action for a later attempt rather than dropping it.
        _resumedPendingSend = false;
        return;
      }

      final action = takePendingAction(
        ref,
        type: ProtectedActionType.sendMessage,
      );
      if (action == null) return;

      final text = (action.extra?['text'] as String?)?.trim() ?? '';
      if (text.isEmpty) return;

      final rawProject = action.extra?['project'];
      if (rawProject is Map) {
        _draftProject = ChatProjectRef.fromFirestore(
          Map<String, dynamic>.from(rawProject),
        );
        _draftProjectConsumed = false;
      }

      _sendFromComposer(text);
    });
  }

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

  Future<void> _send(String text, {required ChatReplyRef? replyTo}) async {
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

  Future<void> _retry(ChatMessage failed) async {
    if (failed.type.isMedia) {
      await _retryMedia(failed);
      return;
    }
    setState(() {
      _pending.removeWhere((m) => m.text == failed.text && m.id == failed.id);
    });

    final project = failed.project;
    if (failed.type == ChatMessageType.project && project != null) {
      await _sendProjectDraft(project, failed.text);
      return;
    }
    await _send(failed.text, replyTo: failed.replyTo);
  }

  String _pendingCaption = '';
  final Map<String, _QueuedMedia> _queuedByTempId = {};

  Future<void> _openAttachSheet() async {
    if (_busySending) return;
    final picked = await showModalBottomSheet<List<ChatAttachment>>(
      context: context,
      showDragHandle: false,
      builder: (_) => ChatAttachSheet(),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final queued = picked.map(_QueuedMedia.fromAttachment).toList();
    await _sendMediaBatch(queued);
  }

  Future<void> _sendMediaBatch(List<_QueuedMedia> items) async {
    if (items.isEmpty) return;
    final uid = ref.read(currentUidProvider);
    if (uid == null) {
      _toast(context, 'You are not signed in.');
      return;
    }
    final role = ref.read(myChatRoleProvider);
    final caption = _pendingCaption;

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

    for (final tempId in tempIds) {
      final media = mediaByTempId[tempId];
      if (media == null) continue;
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
        _failPending(tempId, keepPayload: true);
      }
    }
  }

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

  void _failPending(String tempId, {bool keepPayload = false}) {
    if (!mounted) return;
    if (keepPayload) {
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

  Future<void> _retryMedia(ChatMessage failed) async {
    final queued = _queuedByTempId[failed.id];
    if (queued == null) {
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

      if (recording.durationMs < 700) {
        _toast(context, 'Hold the mic a little longer to record a message.');
        return;
      }

      await _sendMediaBatch([
        _QueuedMedia(
          type: ChatMessageType.voice,
          fileName: recording.fileName,
          bytes: await readPickedFile(recording.path),
          durationMs: recording.durationMs,
        ),
      ]);
    } on VoiceCancelled {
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

  String _otherName({ChatSummary? chat, required bool isOwner}) {
    if (!isOwner) return 'Project Support';
    return (chat?.studentName ?? '').isEmpty ? 'Student' : chat!.studentName;
  }

  List<ChatMessage> _mergeLiveWithPending(
    List<ChatMessage> older,
    List<ChatMessage> live,
    List<ChatMessage> pending,
  ) {
    if (pending.isEmpty) return [...older, ...live];

    final claimed = <int>{};
    final visiblePending = <ChatMessage>[];
    for (final p in pending) {
      if (p.pending == PendingState.failed) {
        visiblePending.add(p);
        continue;
      }
      final idx = _matchLiveCounterpart(live, p, claimed);
      if (idx != null) {
        claimed.add(idx);
      } else {
        visiblePending.add(p);
      }
    }
    return [...older, ...live, ...visiblePending];
  }

  int? _matchLiveCounterpart(
    List<ChatMessage> live,
    ChatMessage pending,
    Set<int> claimed,
  ) {
    for (var i = live.length - 1; i >= 0; i--) {
      if (claimed.contains(i)) continue;
      final l = live[i];
      if (l.senderUid != pending.senderUid) continue;
      if (l.type != pending.type) continue;
      if (l.text != pending.text) continue;
      if (pending.type == ChatMessageType.project &&
          l.project?.id != pending.project?.id) {
        continue;
      }
      if (pending.replyTo?.messageId != l.replyTo?.messageId) continue;
      final delta = l.createdAt
          .difference(pending.createdAt)
          .inMilliseconds
          .abs();
      if (delta > _optimisticMatchWindow.inMilliseconds) continue;
      return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Guests get the real conversation surface. Opening it never asks for an
    // account; the login prompt belongs to Send, inside the composer below.
    final uid = ref.watch(currentUidProvider);
    if (uid == null) return _buildGuestScaffold();

    // A message typed before login is resumed here, on the real chat, exactly
    // once. The action is consumed before the send starts.
    _schedulePendingSendResume();

    final chatAsync = ref.watch(chatProvider(widget.chatId));
    final messagesAsync = ref.watch(chatMessagesProvider(widget.chatId));
    final isOwner = ref.watch(ownerStatusProvider);
    final chat = chatAsync.valueOrNull;
    final live = messagesAsync.valueOrNull;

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
            initialText: widget.draftText,
            replyTo: _replyTo,
            replySenderLabel: _replySenderLabel,
            onCancelReply: _cancelReply,
          ),
        ],
      ),
    );
  }

  /// The conversation surface shown to a guest.
  ///
  /// Deliberately not a login wall: the header, empty state and composer are
  /// all available, and only Send is protected. Media controls are omitted
  /// because they are also write actions and cannot be preserved as a plain
  /// pending payload without uploading before auth.
  Widget _buildGuestScaffold() {
    return Scaffold(
      appBar: ChatHeader(
        title: 'Project Support',
        subtitle: 'Ask about any project',
        name: 'Project Support',
        onBack: widget.isRoot ? null : () => context.pop(),
      ),
      body: Column(
        children: [
          const Expanded(child: _GuestEmptyState()),
          ChatInputBar(
            onSend: _sendAsGuest,
            initialText: widget.draftText,
            clearAfterSend: false,
            inputEnabled: !_recording,
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildHeader(ChatSummary? chat, bool isOwner) {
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
        bottom: widget.appBarBottom,
      );
    }

    return ChatHeader(
      title: 'Project Support',
      subtitle: 'Ask about any project',
      name: 'Project Support',
      onBack: widget.isRoot ? null : () => context.pop(),
      onOpenSharedMedia: () => _openSharedMedia(chat),
      bottom: widget.appBarBottom,
    );
  }

  Widget _buildBody(
    AsyncValue<List<ChatMessage>> messagesAsync,
    ChatSummary? chat,
    bool isOwner,
  ) {
    return messagesAsync.when(
      loading: () => Center(child: CircularProgressIndicator()),
      error: (error, _) => _ErrorState(
        message: 'Could not load this conversation.',
        onRetry: () => ref.invalidate(chatMessagesProvider(widget.chatId)),
      ),
      data: (live) {
        final all = _mergeLiveWithPending(_olderMessages, live, _pending);
        if (all.isEmpty) return const _EmptyState();

        final rows = <Widget>[];
        if (_loadingOlder) {
          rows.add(
            Padding(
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
          final isFocusTarget =
              !_focusedProjectCard &&
              focusId != null &&
              focusId.isNotEmpty &&
              message.type == ChatMessageType.system &&
              message.projectId == focusId;

          final bubble = MessageBubble(
            message: message,
            isMine: message.senderUid == ref.read(currentUidProvider),
            otherName: _otherName(chat: chat, isOwner: isOwner),
            otherAvatarUrl: chat?.photoUrl,
            chatId: widget.chatId,
            onOpenMedia: () => _openMediaViewer(message),
            onReply: () => _selectReply(message, chat: chat, isOwner: isOwner),
            mySenderRole: ref.read(myChatRoleProvider),
            projectTitle: message.projectId != null
                ? (message.project?.title ?? chat?.lastProject?.title)
                : null,
            amountLabel: message.projectId != null
                ? _amountLabelFor(message, chat)
                : null,
            highlightToken:
                focusId != null &&
                    focusId.isNotEmpty &&
                    message.type == ChatMessageType.system &&
                    message.projectId == focusId
                ? _blinkToken
                : 0,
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
          if (_tryFocusProjectCard()) return;
          if (_stickToBottom) _scrollToBottom();
        });

        return ListView(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(vertical: 12),
          children: rows,
        );
      },
    );
  }

  String _dayLabel(DateTime date) => ChatTime.daySeparator(date);
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                Icons.chat_bubble_outline,
                size: 40,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            SizedBox(height: 16),
            Text(
              'Say hi! Ask about any project',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuestEmptyState extends StatelessWidget {
  const _GuestEmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(
                        Icons.chat_bubble_outline,
                        size: 40,
                        color: scheme.primary,
                      ),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Say hi! Ask about any project',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'You can type your message now. You will be asked to log '
                      'in only when you send it.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.cloud_off,
              size: 44,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh),
              label: Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
