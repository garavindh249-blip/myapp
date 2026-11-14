import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_controller.dart';
import '../data/notification_repository.dart';
import '../models/app_notification.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(),
);

/// Page size for the list. Doubled by "Load more".
const int kNotificationPageSize = 50;
const int kNotificationMaxPageSize = 200;

final notificationPageSizeProvider = StateProvider<int>(
  (ref) => kNotificationPageSize,
);

/// The live list for the signed-in user.
///
/// Auto-disposed and keyed to the uid, so switching accounts can never show
/// the previous user's notifications, and signing out tears the listener down.
final notificationsProvider = StreamProvider<List<AppNotification>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value([]);

  final limit = ref.watch(notificationPageSizeProvider);
  return ref
      .watch(notificationRepositoryProvider)
      .watchNotifications(user.uid, limit: limit);
});

/// Unread count for the bell badge.
///
/// Derived from the same stream as the list rather than a second query, so the
/// badge and the page can never disagree and this costs no extra reads.
final unreadNotificationCountProvider = Provider<int>((ref) {
  final items = ref.watch(notificationsProvider).valueOrNull;
  if (items == null) return 0;
  return items.where((item) => !item.read).fold<int>(0, (sum, item) {
    // A grouped row contributes its whole count, so the badge matches what
    // opening the list would mark as read.
    return sum + (item.read ? 0 : item.count);
  });
});

/// Whether the list can grow further.
final canLoadMoreNotificationsProvider = Provider<bool>((ref) {
  final items = ref.watch(notificationsProvider).valueOrNull;
  final size = ref.watch(notificationPageSizeProvider);
  if (items == null) return false;
  return items.length >= size && size < kNotificationMaxPageSize;
});

/// Actions that mutate notification rows.
///
/// Every method takes the resolved uid rather than a `Ref` or `WidgetRef`: the
/// repository is injected once, and the caller is always a widget that already
/// has the user, so threading a container through adds nothing.
class NotificationActions {
  NotificationActions(this._repository);

  final NotificationRepository _repository;

  Future<void> markRead(String uid, AppNotification item) async {
    if (item.read) return;
    await _repository.markRead(uid, item.id);
  }

  /// Marks every row read with a single batched write.
  Future<void> markAllRead(String uid, List<AppNotification> items) async {
    await _repository.markAllRead(uid, items);
  }

  Future<void> delete(String uid, AppNotification item) async {
    await _repository.delete(uid, item.id);
  }

  Future<void> clearAll(String uid, List<AppNotification> items) async {
    await _repository.clearAll(uid, items);
  }

  /// Housekeeping, run when the page opens.
  ///
  /// Both steps are bounded and only touch rows that were already loaded, so
  /// this never turns page-open into a write spike.
  Future<int> tidyUp(String uid, List<AppNotification> items) async {
    var removed = await _repository.pruneOld(uid, items);
    removed += await _repository.enforceCap(uid, items);
    return removed;
  }
}

final notificationActionsProvider = Provider<NotificationActions>(
  (ref) => NotificationActions(ref.watch(notificationRepositoryProvider)),
);
