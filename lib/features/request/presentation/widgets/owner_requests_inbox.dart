import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../notifications/presentation/widgets/notification_bell.dart';
import '../../constants/request_status.dart';
import '../../models/project_request.dart';
import '../../providers/request_providers.dart';
import '../widgets/owner_request_detail_page.dart';
import '../widgets/request_filter_chips.dart';
import '../widgets/request_row_card.dart';

/// The owner's Requests inbox.
///
/// Reads one live stream ([ownerRequestsProvider]) that is shared with the
/// bottom-nav badge, then filters, searches and sorts entirely on the client so
/// no composite Firestore index is ever needed.
class OwnerRequestsInbox extends ConsumerWidget {
  /// When true the inbox is embedded in the Request hub, so its own app bar is
  /// hidden and the hub supplies the title and top safe area.
  final bool embedded;

  /// Inbox sub-option: only requests that need attention — unseen or New.
  /// All Requests uses the full list with the existing search/filter/sort.
  final bool inboxOnly;

  OwnerRequestsInbox({
    super.key,
    this.embedded = false,
    this.inboxOnly = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestsAsync = ref.watch(ownerRequestsProvider);
    final visible = ref.watch(visibleOwnerRequestsProvider);
    final counts = ref.watch(requestStatusCountsProvider);
    final filter = ref.watch(requestFilterProvider);
    final search = ref.watch(requestSearchProvider);

    final total = counts.values.fold<int>(0, (sum, n) => sum + n);
    final isFiltered = filter != null || search.trim().isNotEmpty;
    final inboxItems = inboxOnly
        ? visible
              .where(
                (request) =>
                    request.isUnseen ||
                    request.status == RequestStatus.newRequest,
              )
              .toList()
        : visible;

    final content = RefreshIndicator(
      onRefresh: () async => ref.invalidate(ownerRequestsProvider),
      child: requestsAsync.when(
        loading: () => const _InboxSkeleton(),

        error: (error, _) => InboxErrorView(
          onRetry: () => ref.invalidate(ownerRequestsProvider),
        ),

        data: (all) {
          if (all.isEmpty) {
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  child: _Empty(
                    icon: Icons.inbox_outlined,
                    title: 'No requests yet',
                    subtitle:
                        'Requests from students will appear here as soon as they '
                        'are sent.',
                  ),
                ),
              ],
            );
          }

          if (inboxItems.isEmpty) {
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  child: _Empty(
                    icon: inboxOnly ? Icons.inbox_outlined : Icons.search_off,
                    title: inboxOnly
                        ? 'Nothing needs your attention'
                        : filter != null
                        ? 'No ${filter.toLowerCase()} requests'
                        : 'No matching requests',
                    subtitle: inboxOnly
                        ? 'New and unseen requests will appear here.'
                        : filter != null
                        ? 'Try another filter or search.'
                        : 'Try a different name, college or title.',
                    action: isFiltered && !inboxOnly
                        ? OutlinedButton.icon(
                            onPressed: () {
                              ref.read(requestFilterProvider.notifier).state = null;
                              ref.read(requestSearchProvider.notifier).state = '';
                            },
                            icon: Icon(Icons.filter_alt_off_outlined),
                            label: Text('Clear filters'),
                          )
                        : null,
                  ),
                ),
              ],
            );
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: TextEditingController(text: search)
                          ..selection = TextSelection.fromPosition(TextPosition(offset: search.length)),
                        onChanged: (value) =>
                            ref.read(requestSearchProvider.notifier).state = value,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Search by name, college or title',
                          prefixIcon: Icon(Icons.search, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        icon: const Icon(Icons.tune),
                        tooltip: 'Filters',
                        onPressed: () => showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (sheetContext) => const _RequestFilterBottomSheet(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              RequestFilterChips(
                selected: filter,
                counts: counts,
                onChanged: (value) =>
                    ref.read(requestFilterProvider.notifier).state = value,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 24),
                  physics: AlwaysScrollableScrollPhysics(),
                  itemCount: inboxItems.length,
                  itemBuilder: (context, index) {
                    final request = inboxItems[index];
                    return Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: RequestRowCard(
                        request: request,
                        onTap: () => _openDetail(context, request),
                      ),
                    );
                  },
                ),
              ),
              if (!inboxOnly && total >= 200)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    'Showing the $total most recent requests.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );

    if (embedded) {
      return SafeArea(top: false, child: content);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Requests',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        surfaceTintColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        actions: [NotificationBell()],
      ),
      body: content,
    );
  }

  void _openDetail(BuildContext context, ProjectRequest request) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            OwnerRequestDetailPage(requestId: request.id, request: request),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  const _Empty({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            ),
            SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Five placeholder cards, matching the collection skeletons.
class _InboxSkeleton extends StatelessWidget {
  const _InboxSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: List.generate(
        5,
        (_) => Container(
          margin: EdgeInsets.only(bottom: 10),
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 14,
                width: 180,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              SizedBox(height: 12),
              Container(
                height: 12,
                width: 140,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              SizedBox(height: 14),
              Container(
                height: 10,
                width: 200,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Local error view so the inbox keeps its own dependency footprint.
class InboxErrorView extends StatelessWidget {
  final VoidCallback onRetry;

  InboxErrorView({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off,
              size: 44,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            SizedBox(height: 12),
            Text(
              'Could not load requests',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Please check your connection and try again.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh),
              label: Text('Retry'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.primary,
                side: BorderSide(color: Theme.of(context).colorScheme.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestFilterBottomSheet extends ConsumerWidget {
  const _RequestFilterBottomSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final byDeadline = ref.watch(requestSortByDeadlineProvider);
    final hideJunk = ref.watch(hideJunkProvider);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Sort & Filter',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: scheme.onSurface),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const Divider(),
          const SizedBox(height: 8),
          Text('Sort by', style: TextStyle(fontWeight: FontWeight.bold, color: scheme.onSurface)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Newest'),
                selected: !byDeadline,
                onSelected: (val) {
                  ref.read(requestSortByDeadlineProvider.notifier).state = false;
                },
              ),
              ChoiceChip(
                label: const Text('Deadline'),
                selected: byDeadline,
                onSelected: (val) {
                  ref.read(requestSortByDeadlineProvider.notifier).state = true;
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('Hide junk requests'),
            subtitle: const Text('Hide requests that need review'),
            value: hideJunk,
            onChanged: (val) {
              ref.read(hideJunkProvider.notifier).state = val;
            },
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Apply'),
            ),
          ),
        ],
      ),
    );
  }
}
