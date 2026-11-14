import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../constants/request_status.dart';
import '../../models/project_request.dart';
import '../../providers/request_providers.dart';
import '../widgets/request_row_card.dart';
import '../widgets/status_sheet.dart';

/// Full view of one request for the owner, with the status and price actions.
///
/// Opening the page marks the request seen once, which clears its unread dot
/// and the bottom-nav badge.
class OwnerRequestDetailPage extends ConsumerStatefulWidget {
  final String requestId;

  /// Snapshot used for the first frame so the page is never blank while the
  /// live snapshot arrives.
  final ProjectRequest request;

  OwnerRequestDetailPage({
    super.key,
    required this.requestId,
    required this.request,
  });

  @override
  ConsumerState<OwnerRequestDetailPage> createState() =>
      _OwnerRequestDetailPageState();
}

class _OwnerRequestDetailPageState
    extends ConsumerState<OwnerRequestDetailPage> {
  bool _markingSeen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _markSeen());
  }

  /// Writes `seenByOwner: true` once. A revisit never rewrites it.
  Future<void> _markSeen() async {
    if (_markingSeen || !widget.request.isUnseen) return;
    _markingSeen = true;
    try {
      await ref.read(requestRepositoryProvider).markSeen(widget.requestId);
    } catch (_) {
      // Best effort: the dot may stay, the page still works.
      _markingSeen = false;
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _changeStatus(ProjectRequest request) async {
    final next = await showStatusSheet(context, request.status);
    if (next == null || !mounted) return;

    final previous = request.status;
    final repo = ref.read(requestRepositoryProvider);

    try {
      await repo.updateStatus(widget.requestId, next);
    } catch (_) {
      _toast('Could not change the status. Please try again.');
      return;
    }
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Status set to $next'),
          duration: Duration(seconds: 5),
          action: SnackBarAction(
            label: 'Undo',
            // Reverts to the previous value. Client-side only, so it works on
            // whichever device actually tapped it.
            onPressed: () async {
              try {
                await repo.updateStatus(widget.requestId, previous);
              } catch (_) {
                _toast('Could not undo. Please change it back manually.');
              }
            },
          ),
        ),
      );
  }

  Future<void> _setPrice(ProjectRequest request) async {
    final result = await showPriceDialog(context, current: request.quotedPrice);
    if (result == null || !mounted) return;

    try {
      await ref
          .read(requestRepositoryProvider)
          .setQuotedPrice(
            widget.requestId,
            result.cleared ? null : result.value,
          );
    } catch (_) {
      _toast('Could not save the price. Please try again.');
      return;
    }
    if (!mounted) return;
    _toast(result.cleared ? 'Quoted price cleared' : 'Price saved');
  }

  Future<void> _openChat(ProjectRequest request) async {
    final chatId = request.chatId ?? request.uid;

    // Older requests were submitted before the student ever messaged, so the
    // chat document may not exist. Check first: navigating to a missing chat
    // would leave the owner staring at an empty conversation.
    try {
      final exists = await ref
          .read(requestRepositoryProvider)
          .chatExists(chatId);
      if (!mounted) return;
      if (!exists) {
        _toast('This student has not started a chat yet');
        return;
      }
      context.push('/chat/$chatId');
    } catch (_) {
      if (mounted) _toast('Could not open the chat. Please try again.');
    }
  }

  Future<void> _copyDetails(ProjectRequest request) async {
    await Clipboard.setData(ClipboardData(text: requestSummaryText(request)));
    if (mounted) _toast('Details copied to clipboard');
  }

  @override
  Widget build(BuildContext context) {
    // The live snapshot wins, so an Undo or a second device shows up here.
    final live = ref.watch(ownerRequestsProvider).valueOrNull;
    final request =
        live?.where((r) => r.id == widget.requestId).firstOrNull ??
        widget.request;

    final due = request.finalSubmissionDate.toDate();
    final days = RequestRowCard.daysLeft(request.finalSubmissionDate);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Request',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(16),
          children: [
            // ---- Student ----
            _Card(
              children: [
                const _CardTitle('Student'),
                _Row(label: 'Name', value: request.studentName),
                _Row(label: 'College', value: request.college),
                _Row(label: 'Department', value: request.department),
                _Row(label: 'Email', value: request.email),
              ],
            ),
            SizedBox(height: 14),

            // ---- Request ----
            _Card(
              children: [
                const _CardTitle('Request'),
                Text(
                  request.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                SizedBox(height: 10),
                // Selectable so the owner can copy a line out of it.
                SelectableText(
                  request.description,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            SizedBox(height: 14),

            // ---- Dates ----
            _Card(
              children: [
                const _CardTitle('Dates'),
                _Row(
                  label: 'Submission date',
                  value: DateFormat('d MMM yyyy').format(due),
                ),
                _Row(
                  label: 'Days left',
                  value: days < 0
                      ? 'Overdue by ${-days} day${days == -1 ? '' : 's'}'
                      : days == 0
                      ? 'Due today'
                      : '$days day${days == 1 ? '' : 's'}',
                ),
                _Row(
                  label: 'Requested on',
                  value: DateFormat(
                    'd MMM yyyy',
                  ).format(request.createdAt.toDate()),
                ),
              ],
            ),
            SizedBox(height: 14),

            // ---- Status and price ----
            _Card(
              children: [
                const _CardTitle('Status'),
                Row(
                  children: [
                    RequestStatusChip(status: request.status),
                    Spacer(),
                    Text(
                      request.hasQuotedPrice
                          ? 'Quoted ₹${request.quotedPrice}'
                          : 'No price quoted',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: request.hasQuotedPrice
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            SizedBox(height: 20),

            // ---- Actions ----
            _ActionTile(
              icon: Icons.chat_bubble_outline,
              label: 'Open chat',
              onTap: () => _openChat(request),
            ),
            _ActionTile(
              icon: Icons.swap_horiz,
              label: 'Change status',
              onTap: () => _changeStatus(request),
            ),
            _ActionTile(
              icon: request.hasQuotedPrice
                  ? Icons.edit_outlined
                  : Icons.sell_outlined,
              label: request.hasQuotedPrice
                  ? 'Change quoted price'
                  : 'Set quoted price',
              onTap: () => _setPrice(request),
            ),
            _ActionTile(
              icon: Icons.copy_all_outlined,
              label: 'Copy details',
              onTap: () => _copyDetails(request),
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final List<Widget> children;

  const _Card({required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

class _CardTitle extends StatelessWidget {
  final String text;

  const _CardTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.3,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;

  const _Row({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: Theme.of(context).colorScheme.primary, size: 21),
        ),
        title: Text(
          label,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        trailing: Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
