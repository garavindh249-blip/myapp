import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/notification_center_providers.dart';

/// The bell that opens the Notification Center.
///
/// One reusable widget for every header, so the badge, the icon and the route
/// can never drift apart between screens. The count comes from the same stream
/// as the list itself, so the badge is never a second, disagreeing query.
class NotificationBell extends ConsumerWidget {
  NotificationBell({super.key, this.onTap});

  /// Lets a header open the list without a route change. When null the bell
  /// pushes `/notifications`.
  final VoidCallback? onTap;

  /// Badge numbers above this all collapse, so the label never stretches the
  /// action bar on a narrow phone.
  static const int maxLabel = 99;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(unreadNotificationCountProvider);
    final shown = count > maxLabel ? '$maxLabel+' : '$count';

    return IconButton(
      tooltip: count > 0 ? '$count unread notifications' : 'Notifications',
      onPressed: () {
        if (onTap != null) {
          onTap!();
        } else {
          context.push('/notifications');
        }
      },
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(
          shown,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
        ),
        backgroundColor: Theme.of(context).colorScheme.error,
        textColor: Theme.of(context).colorScheme.onError,
        child: Icon(Icons.notifications_none),
      ),
    );
  }
}

/// A compact bell for headers that cannot use an [IconButton], such as the
/// student's request form which has no app bar at all.
class NotificationBellBar extends ConsumerWidget {
  NotificationBellBar({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 19,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              if (subtitle != null) ...[
                SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        NotificationBell(),
      ],
    );
  }
}
