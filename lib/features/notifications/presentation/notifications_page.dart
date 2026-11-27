import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/auth_guard.dart';
import '../../auth/auth_controller.dart';
// `authStateProvider` exists in both auth_controller (AppUser) and
// collection_providers (FirebaseAuth User). This page wants the AppUser one for
// the uid, so the collection one is hidden here.
import '../../collection/providers/collection_providers.dart'
    hide authStateProvider;
import '../models/app_notification.dart';
import '../providers/notification_center_providers.dart';
import 'widgets/notification_row.dart';

/// The in-app Notification Center.
///
/// This is the reliable half of notifications: the rows are written to Firestore
/// by the notify-push function for every verified event, whether or not a push
/// token exists and whether or not the operating system displayed anything. A
/// phone that has notifications switched off still sees everything here.
class NotificationsPage extends ConsumerStatefulWidget {
  /// Optional tab bar rendered at the bottom of the app bar when embedded
  /// inside the Messages hub.
  final PreferredSizeWidget? appBarBottom;

  NotificationsPage({super.key, this.appBarBottom});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  @override
  void initState() {
    super.initState();
    // Housekeeping runs once, after the first rows have loaded, and is bounded
    // so opening the page can never produce a write spike.
    ref.listenManual(notificationsProvider, (previous, next) {
      if (previous?.hasValue == true) return;
      final items = next.valueOrNull;
      final uid = ref.read(authStateProvider).valueOrNull?.uid;
      if (items == null || items.isEmpty || uid == null) return;
      ref.read(notificationActionsProvider).tidyUp(uid, items);
    });
  }

  String? _uid() => ref.read(authStateProvider).valueOrNull?.uid;

  Future<void> _open(AppNotification item) async {
    final uid = _uid();
    if (uid == null) return;

    await ref.read(notificationActionsProvider).markRead(uid, item);
    if (!mounted) return;

    final requestId = item.requestId;
    final chatId = item.chatId;

    // A request row can belong to either side: the student goes to My Requests,
    // the owner to the inbox that holds everybody's. The owner is the only
    // account that can read somebody else's request, so this is decided from
    // the account rather than guessed. `/requests` is the owner's Requests tab.
    if (item.type == AppNotificationType.request ||
        item.type == AppNotificationType.status ||
        item.type == AppNotificationType.price) {
      if (requestId != null && requestId.isNotEmpty) {
        final isOwner = ref.read(ownerStatusProvider);
        context.push(isOwner ? '/requests' : '/my-requests');
        return;
      }
    }

    if (chatId != null && chatId.isNotEmpty) {
      context.push('/chat/$chatId');
      return;
    }

    context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final isGuest = ref.watch(authStateProvider).valueOrNull == null;

    // Guests may open the page, but the personal feed is not loaded for them:
    // there is nothing to query, and no placeholder rows are invented. This
    // also avoids touching Firestore without an account.
    if (isGuest) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            'Notifications',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
          surfaceTintColor: Theme.of(context).colorScheme.surface,
          elevation: 0,
          bottom: widget.appBarBottom,
        ),
        body: _Centered(
          icon: Icons.notifications_none,
          title: 'Log in for personal notifications',
          subtitle:
              'Request updates, price quotes and new messages are private '
              'to your account. Log in to see them here, or keep browsing '
              'as a guest.',
          action: FilledButton.tonalIcon(
            onPressed: () => executeWithAuth(
              ref: ref,
              context: context,
              type: ProtectedActionType.signIn,
              onAuthenticated: () {},
            ),
            icon: Icon(Icons.login, size: 18),
            label: Text('Log in'),
          ),
        ),
      );
    }

    final async_ = ref.watch(notificationsProvider);
    final actions = ref.read(notificationActionsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Notifications',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        surfaceTintColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        actions: [
          async_.maybeWhen(
              data: (items) => items.isEmpty
                  ? SizedBox.shrink()
                  : PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert),
                      onSelected: (value) async {
                        final uid = _uid();
                        if (uid == null) return;
                        if (value == 'readAll') {
                          await actions.markAllRead(uid, items);
                        } else if (value == 'clearAll') {
                          await actions.clearAll(uid, items);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'readAll',
                          enabled: items.any((item) => !item.read),
                          child: Row(
                            children: [
                              Icon(Icons.done_all, size: 18),
                              SizedBox(width: 10),
                              Text('Mark all as read'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'clearAll',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_sweep_outlined,
                                size: 18,
                                color: Theme.of(context).colorScheme.error,
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Clear all',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
              orElse: () => SizedBox.shrink(),
            ),
        ],
        bottom: widget.appBarBottom,
      ),
      body: async_.when(
        loading: () => Center(child: CircularProgressIndicator()),
        error: (error, _) => _Centered(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load notifications',
          subtitle: 'Check your connection and try again.',
          action: FilledButton.tonalIcon(
            onPressed: () => ref.invalidate(notificationsProvider),
            icon: Icon(Icons.refresh, size: 18),
            label: Text('Retry'),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const _Centered(
              icon: Icons.notifications_none,
              title: 'No notifications yet',
              subtitle:
                  'Request updates, price quotes and new messages will appear '
                  'here.',
            );
          }

          // Computed once per data emission rather than per row, so scrolling
          // does not re-derive the day headers.
          final entries = _withHeaders(items);
          final canLoadMore = ref.watch(canLoadMoreNotificationsProvider);
          final pageSize = ref.watch(notificationPageSizeProvider);

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(notificationsProvider),
            child: ListView.builder(
              padding: EdgeInsets.only(bottom: 24),
              physics: AlwaysScrollableScrollPhysics(),
              itemCount: entries.length + (canLoadMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= entries.length) {
                  return Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          ref
                              .read(notificationPageSizeProvider.notifier)
                              .state = (pageSize + kNotificationPageSize).clamp(
                            kNotificationPageSize,
                            kNotificationMaxPageSize,
                          );
                        },
                        icon: Icon(Icons.expand_more, size: 18),
                        label: Text('Load more'),
                      ),
                    ),
                  );
                }

                final row = entries[index];
                if (row.header != null) {
                  return NotificationDayHeader(day: row.header!);
                }

                final item = row.item!;
                final uid = _uid();
                return NotificationRow(
                  item: item,
                  onTap: () => _open(item),
                  onDelete: uid == null
                      ? () {}
                      : () => actions.delete(uid, item),
                );
              },
            ),
          );
        },
      ),
    );
  }

  /// Inserts a day header whenever the day changes.
  ///
  /// The list arrives ordered by `updatedAt` descending, so a single pass is
  /// enough and the result is already in display order.
  static List<_Entry> _withHeaders(List<AppNotification> items) {
    final entries = <_Entry>[];
    DateTime? last;
    for (final item in items) {
      final day = DateTime(
        item.updatedAt.year,
        item.updatedAt.month,
        item.updatedAt.day,
      );
      if (last == null || day != last) {
        entries.add(_Entry.header(item.updatedAt));
        last = day;
      }
      entries.add(_Entry.row(item));
    }
    return entries;
  }
}

class _Entry {
  const _Entry.header(this.header) : item = null;
  const _Entry.row(this.item) : header = null;

  final DateTime? header;
  final AppNotification? item;
}

class _Centered extends StatelessWidget {
  const _Centered({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 52,
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            if (action != null) ...[SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}
