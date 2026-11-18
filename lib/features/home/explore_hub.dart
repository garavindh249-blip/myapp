import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets/hub_tab_bar.dart';
import '../../shared/widgets/lazy_indexed_stack.dart';
import '../collection/collection_tab.dart';
import '../collection/presentation/widgets/collection_cat_chips.dart';
import '../collection/presentation/widgets/collection_grid.dart';
import '../collection/presentation/widgets/owner_upload_button.dart';
import '../collection/providers/collection_providers.dart';
import '../notifications/presentation/widgets/notification_bell.dart';
import '../payments/providers/purchases_providers.dart';
import '../profile/data/profile_providers.dart';

/// Tab 1: Explore.
///
/// Every user gets the same first tab. The sub-options are:
///   0. All Projects — the existing Collection tab (search + category chips).
///   1. Saved       — the existing Saved Projects page, without its own app bar.
///   2. Purchased   — the existing My Purchases page, without its own app bar.
///
/// The hub owns the app bar, actions, the search field and the top safe area.
/// Embedded child content does not render its own title/actions so there is no
/// double header.
class ExploreHub extends ConsumerStatefulWidget {
  const ExploreHub({super.key});

  @override
  ConsumerState<ExploreHub> createState() => _ExploreHubState();
}

class _ExploreHubState extends ConsumerState<ExploreHub> {
  int _index = 0;
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    ref.read(searchQueryProvider.notifier).state = _searchController.text.trim();
  }

  String get _placeholder {
    switch (_index) {
      case 1:
        return 'Search saved...';
      case 2:
        return 'Search purchases...';
      default:
        return 'Search projects...';
    }
  }

  Widget _savedFilteredTab() {
    final query = ref.watch(searchQueryProvider);
    final savedAsync = ref.watch(savedProjectsProvider);

    return savedAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const Center(child: Text('Could not load saved projects')),
      data: (projects) {
        final filtered = query.isEmpty
            ? projects
            : projects
                .where((p) =>
                    p.title.toLowerCase().contains(query.toLowerCase()))
                .toList();
        if (filtered.isEmpty && query.isNotEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No saved projects match "$query"'),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(savedProjectsProvider);
            ref.invalidate(savedProjectIdsProvider);
          },
          child: Column(
            children: [
              Expanded(
                child: CollectionGrid(
                  projects: filtered,
                  noResults: query.isNotEmpty && filtered.isEmpty,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _purchasedFilteredTab() {
    final query = ref.watch(searchQueryProvider);
    final purchasesAsync = ref.watch(myPurchasesProvider);

    return purchasesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const Center(child: Text('Could not load your purchases')),
      data: (items) {
        final filtered = query.isEmpty
            ? items
            : items
                .where((item) =>
                    item.title.toLowerCase().contains(query.toLowerCase()))
                .toList();
        if (filtered.isEmpty && query.isNotEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No purchases match "$query"'),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(myPurchasesProvider),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: filtered.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) => _PurchaseRow(item: filtered[index]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(ownerStatusProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore'),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        actions: [
          if (isOwner) OwnerUploadButton(),
          NotificationBell(),
        ],
      ),
      body: Column(
        children: [
          // Search field — always visible, shared across all tabs.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: _placeholder,
                prefixIcon: Icon(Icons.search_rounded, color: scheme.primary),
                suffixIcon: _searchController.text.trim().isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          ref.read(searchQueryProvider.notifier).state = '';
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (value) =>
                  ref.read(searchQueryProvider.notifier).state = value.trim(),
            ),
          ),
          const SizedBox(height: 8),
          // Tab bar — sticks below search while content scrolls inside each tab.
          HubTabBar(
            selectedIndex: _index,
            onSelected: (index) {
              if (index != _index) setState(() => _index = index);
            },
            items: const [
              HubTabItem(label: 'All Projects'),
              HubTabItem(label: 'Saved'),
              HubTabItem(label: 'Purchased'),
            ],
          ),
          // Category chips only on the first tab.
          if (_index == 0) ...[
            const SizedBox(height: 12),
            CollectionCatChips(),
            const SizedBox(height: 12),
          ],
          // Each sub-tab fills the remaining space.
          Expanded(
            child: LazyIndexedStack(
              index: _index,
              children: [
                CollectionTab(embedded: true),
                _savedFilteredTab(),
                _purchasedFilteredTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimal purchase row, reused here so the purchased tab can show results
/// without pulling in the full profile-page UI.
class _PurchaseRow extends StatelessWidget {
  final dynamic item;

  const _PurchaseRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final purchase = (item as PurchasedProject).purchase;
    final scheme = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.folder_outlined, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '₹${purchase.amountRupees} · Paid',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
