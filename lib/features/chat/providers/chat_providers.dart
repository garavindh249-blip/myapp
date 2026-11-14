import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_controller.dart';
// `authStateProvider` exists in both auth_controller (AppUser) and
// collection_providers (FirebaseAuth User). Chat uses the AppUser one, so the
// collection one is hidden here.
import '../../collection/providers/collection_providers.dart'
    hide authStateProvider;
import '../data/chat_media_picker.dart';
import '../data/chat_repository.dart';
import '../data/voice_recorder.dart';
import '../models/chat_message.dart';
import '../models/chat_summary.dart';

// Re-exported so chat callers get the owner check from one place.
export '../../collection/providers/collection_providers.dart'
    show ownerStatusProvider;

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  return ChatRepository(firestore: ref.read(firestoreProvider));
});

/// Signed-in uid, or null while loading / signed out.
final currentUidProvider = Provider<String?>((ref) {
  return ref.watch(authStateProvider).valueOrNull?.uid;
});

/// Which side of every chat this device is: 'student' or 'owner'.
final myChatRoleProvider = Provider<String>((ref) {
  return ref.watch(ownerStatusProvider) ? 'owner' : 'student';
});

/// The chat document of the signed-in student (null when it does not exist).
final myChatProvider = StreamProvider<ChatSummary?>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(null);
  return ref.read(chatRepositoryProvider).watchChat(uid);
});

/// Owner inbox: every chat that has at least one message, newest first.
final ownerInboxProvider = StreamProvider<List<ChatSummary>>((ref) {
  if (!ref.watch(ownerStatusProvider)) return Stream.value([]);
  return ref.read(chatRepositoryProvider).watchOwnerInbox();
});

/// Sum of unread counters for the current viewer, shown as a nav badge.
final unreadTotalProvider = Provider<int>((ref) {
  final role = ref.watch(myChatRoleProvider);
  if (role == 'owner') {
    final inbox =
        ref.watch(ownerInboxProvider).valueOrNull ?? const <ChatSummary>[];
    return inbox.fold<int>(0, (sum, c) => sum + c.unreadForOwner);
  }
  return ref.watch(myChatProvider).valueOrNull?.unreadForStudent ?? 0;
});

/// Identity written into a chat document when the student is the sender.
/// The owner also needs one to create nothing — he only replies to existing
/// chats, so his identity is read from the chat document instead.
final myChatIdentityProvider = Provider<ChatIdentity?>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final profile = ref.watch(userProfileProvider).valueOrNull;
  if (user == null || profile == null) return null;
  return ChatIdentity(
    uid: user.uid,
    name: profile.name,
    college: profile.college,
    department: profile.department,
    photoUrl: profile.photoUrl ?? user.photoUrl,
  );
});

/// A stream that emits nothing and never closes.
///
/// Used while Firebase Auth is still restoring a session. Returning this keeps
/// the provider in `AsyncLoading` (so the UI shows its spinner) instead of
/// starting a Firestore listener with no credential — which the rules deny, and
/// whose error is terminal until something invalidates the provider.
Stream<T> _pendingUntilSignedIn<T>() => Stream<T>.multi((_) {});

/// The live newest page of a chat (oldest first).
///
/// GATED ON AUTH for the same reason as [publishedProjectsProvider]: starting
/// `chats/{id}/messages` before the session is restored fails with
/// PERMISSION_DENIED (the chat read rules require `request.auth`), and that
/// error would otherwise stick until the user taps Retry — the reported "chat
/// only opens after Refresh". Watching [currentUidProvider] re-runs the stream
/// the moment auth resolves.
final chatMessagesProvider = StreamProvider.family<List<ChatMessage>, String>((
  ref,
  chatId,
) {
  if (ref.watch(currentUidProvider) == null) {
    return _pendingUntilSignedIn<List<ChatMessage>>();
  }
  return ref.read(chatRepositoryProvider).watchLatestMessages(chatId);
});

final chatProvider = StreamProvider.family<ChatSummary?, String>((ref, chatId) {
  if (ref.watch(currentUidProvider) == null) {
    return _pendingUntilSignedIn<ChatSummary?>();
  }
  return ref.read(chatRepositoryProvider).watchChat(chatId);
});

final chatActionsProvider = Provider<ChatActions>((ref) {
  return ChatActions(
    repository: ref.read(chatRepositoryProvider),
    identity: () => ref.read(myChatIdentityProvider),
  );
});

/// Live picker + recorder, owned by the app so they survive navigation between
/// two chats (a student has only one, the owner has many).
final chatMediaPickerProvider = Provider<ChatMediaPicker>((ref) {
  final picker = ChatMediaPicker();
  ref.onDispose(picker.dispose);
  return picker;
});

final voiceRecorderProvider = Provider<VoiceRecorder>((ref) {
  final recorder = VoiceRecorder();
  ref.onDispose(recorder.dispose);
  return recorder;
});

/// Sends messages and marks chats as read. Kept as a plain class so the
/// optimistic UI can call it directly and handle failures itself.
class ChatActions {
  final ChatRepository repository;
  final ChatIdentity? Function() identity;

  ChatActions({required this.repository, required this.identity});

  Future<void> sendText({
    required String chatId,
    required String senderUid,
    required String senderRole,
    required String text,
    ChatReplyRef? replyTo,
  }) {
    final id = identity();
    if (id == null) throw Exception('Your profile is still loading.');
    return repository.sendTextMessage(
      chatId: chatId,
      senderUid: senderUid,
      senderRole: senderRole,
      text: text,
      identity: id,
      replyTo: replyTo,
    );
  }

  /// Sends the project card a "Buy" / "Message" button leads to.
  ///
  /// Returns the new message's id so a caller can correlate the backend's
  /// automatic reply with the message that triggered it.
  Future<String> sendProject({
    required String chatId,
    required String senderUid,
    required String senderRole,
    required ChatProjectRef project,
    required String text,
  }) {
    final id = identity();
    if (id == null) throw Exception('Your profile is still loading.');
    return repository.sendProjectMessage(
      chatId: chatId,
      senderUid: senderUid,
      senderRole: senderRole,
      project: project,
      text: text,
      identity: id,
    );
  }

  /// Posts one media message and its chat summary in a single batch.
  Future<void> sendMedia({
    required String chatId,
    required String senderUid,
    required String senderRole,
    required ChatMessageType type,
    required ChatMediaRef media,
    String text = '',
  }) {
    final id = identity();
    if (id == null) throw Exception('Your profile is still loading.');
    return repository.sendMediaMessage(
      chatId: chatId,
      senderUid: senderUid,
      senderRole: senderRole,
      type: type,
      media: media,
      text: text,
      identity: id,
    );
  }

  /// STUDENT resets unreadForStudent, OWNER resets unreadForOwner.
  Future<void> markRead({required String chatId, required String myRole}) {
    return repository.markOtherSideRead(chatId: chatId, myRole: myRole);
  }
}
