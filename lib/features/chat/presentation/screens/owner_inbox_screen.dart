import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../notifications/presentation/widgets/notification_bell.dart';
import '../../providers/chat_providers.dart';
import '../widgets/inbox_row.dart';

/// Owner-only inbox: every student conversation, newest activity first.
///
/// Students never see this screen; their Messages tab opens their own chat.
class OwnerInboxScreen extends ConsumerWidget {
  /// Optional tab bar rendered at the bottom of the app bar when embedded
  /// inside the Messages hub.
  final PreferredSizeWidget? appBarBottom;
  final bool embedded;

  OwnerInboxScreen({super.key, this.appBarBottom, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inboxAsync = ref.watch(ownerInboxProvider);

    final content = inboxAsync.when(
      loading: () => Center(child: CircularProgressIndicator()),
      error: (error, _) => _InboxMessage(
        icon: Icons.cloud_off,
        title: 'Could not load your inbox',
        subtitle: 'Check your connection and try again.',
        actionLabel: 'Retry',
        onAction: () => ref.invalidate(ownerInboxProvider),
      ),
      data: (chats) {
        if (chats.isEmpty) {
          return const _InboxMessage(
            icon: Icons.forum_outlined,
            title: 'No conversations yet',
            subtitle:
                'When a student messages you about a project, the chat appears here.',
          );
        }
        return ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: chats.length,
          separatorBuilder: (_, index) => Divider(
            height: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          itemBuilder: (context, index) {
            final chat = chats[index];
            return InboxRow(
              chat: chat,
              onTap: () => context.push('/chat/${chat.id}'),
            );
          },
        );
      },
    );

    if (embedded) {
      return Material(child: SafeArea(top: false, child: content));
    }

    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text('Messages', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [NotificationBell()],
        bottom: appBarBottom,
      ),
      body: content,
    );
  }
}

class _InboxMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _InboxMessage({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(26),
              ),
              child: Icon(icon, size: 42, color: Theme.of(context).colorScheme.primary),
            ),
            SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (actionLabel != null) ...[
              SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: onAction,
                icon: Icon(Icons.refresh),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
