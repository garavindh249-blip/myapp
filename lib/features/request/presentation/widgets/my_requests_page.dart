import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../core/auth/auth_guard.dart';
import '../../constants/request_status.dart';
import '../../../auth/auth_controller.dart' show authStateProvider;
import '../../providers/request_providers.dart';
import '../../models/project_request.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../chat/providers/chat_providers.dart';

class MyRequestsPage extends ConsumerWidget {
  /// When true the page is embedded in the Request hub, so its own app bar is
  /// hidden and the hub supplies the title and top safe area.
  final bool embedded;

  const MyRequestsPage({super.key, this.embedded = false});

  static String _formatDate(Timestamp timestamp) {
    final date = timestamp.toDate();
    return DateFormat('d MMM yyyy').format(date);
  }

  static Color _statusColor(String status) => RequestStatus.colorFor(status);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(authStateProvider).valueOrNull == null;
    if (isGuest) {
      return Scaffold(
        appBar: embedded
            ? null
            : AppBar(
                title: Text('My Requests'),
                elevation: 0,
                surfaceTintColor: Colors.transparent,
              ),
        body: SafeArea(
          child: _guestEmptyState(context, ref),
        ),
      );
    }

    final requestsAsync = ref.watch(myRequestsStreamProvider);

    final content = requestsAsync.when(
      data: (requests) {
        if (requests.isEmpty) {
          return _buildEmptyState(context);
        }
        return ListView.separated(
          padding: EdgeInsets.all(16),
          itemCount: requests.length,
          separatorBuilder: (_, _) => SizedBox(height: 12),
          itemBuilder: (context, index) {
            final request = requests[index];
            return _RequestCard(
              request: request,
              formatDate: _formatDate,
              statusColor: _statusColor,
            );
          },
        );
      },
      loading: () =>
          Center(child: CircularProgressIndicator(color: Theme.of(context).colorScheme.primary)),
      error: (e, _) {
        debugPrint('Failed to load my requests: $e');
        return Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Could not load your requests. Please try again.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => ref.invalidate(myRequestsStreamProvider),
                  icon: Icon(Icons.refresh),
                  label: Text('Retry'),
                ),
              ],
            ),
          ),
        );
      },
    );

    return Scaffold(
      appBar: embedded
          ? null
          : AppBar(
              title: Text('My Requests'),
              elevation: 0,
              surfaceTintColor: Colors.transparent,
            ),
      body: embedded ? SafeArea(child: content) : content,
    );
  }

  Widget _guestEmptyState(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(
                Icons.assignment_outlined,
                size: 48,
                color: scheme.primary,
              ),
            ),
            SizedBox(height: 24),
            Text(
              'Log in to track requests',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text(
              'Your submitted project requests and their status live with '
              'your account. Log in to see them, or keep browsing as a guest.',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => executeWithAuth(
                ref: ref,
                context: context,
                type: ProtectedActionType.signIn,
                onAuthenticated: () {},
              ),
              icon: const Icon(Icons.login, size: 18),
              label: const Text('Log in'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(
                Icons.assignment_outlined,
                size: 48,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            SizedBox(height: 24),
            Text(
              'No requests yet',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text(
              'Your submitted project requests will appear here.',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  final ProjectRequest request;
  final String Function(Timestamp) formatDate;
  final Color Function(String) statusColor;

  const _RequestCard({
    required this.request,
    required this.formatDate,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        request.description,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 12),
                _StatusChip(status: request.status, statusColor: statusColor),
              ],
            ),
            // Quoted price, shown only once the owner has set one.
            if (request.hasQuotedPrice) ...[
              SizedBox(height: 12),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.sell_outlined,
                      size: 15,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Quoted price: ₹${request.quotedPrice}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                SizedBox(width: 6),
                Text(
                  'Due: ${formatDate(request.finalSubmissionDate)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                Spacer(),
                Text(
                  'Submitted ${formatDate(request.createdAt)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: Consumer(
                builder: (context, ref, child) {
                  return OutlinedButton.icon(
                    onPressed: () {
                      final uid = ref.read(currentUidProvider);
                      if (uid == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('You are not signed in.')),
                        );
                        return;
                      }
                      final chatId = request.chatId;
                      if (chatId == null || chatId.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Conversation is not available for this request.',
                            ),
                          ),
                        );
                        return;
                      }
                      openChat(context, chatId);
                    },
                    icon: const Icon(Icons.chat_bubble_outline, size: 16),
                    label: const Text('View Conversation'),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  final Color Function(String) statusColor;

  const _StatusChip({required this.status, required this.statusColor});

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
