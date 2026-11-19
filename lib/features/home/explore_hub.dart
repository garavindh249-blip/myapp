import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/project_constants.dart';
import '../collection/collection_tab.dart';
import '../collection/presentation/widgets/collection_cat_chips.dart';
import '../collection/presentation/widgets/owner_upload_button.dart';
import '../collection/providers/collection_providers.dart';
import '../notifications/presentation/widgets/notification_bell.dart';

/// Tab 1: Explore.
class ExploreHub extends ConsumerStatefulWidget {
  const ExploreHub({super.key});

  @override
  ConsumerState<ExploreHub> createState() => _ExploreHubState();
}

class _ExploreHubState extends ConsumerState<ExploreHub> {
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

  int _getActiveFilterCount() {
    int count = 0;
    if (ref.read(selectedCategoryProvider) != null) count++;
    if (ref.read(projectPriceRangeProvider) != null) count++;
    if (ref.read(onlyAvailableProvider)) count++;
    return count;
  }

  void _showFilterSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => const _FilterBottomSheet(),
    );
  }

  void _showSortMenu(BuildContext context, ColorScheme scheme) {
    final currentSort = ref.read(projectSortOptionProvider);
    showMenu(
      context: context,
      color: scheme.surface,
      constraints: const BoxConstraints(minWidth: 200),
      items: [
        _buildSortMenuItem('Newest', ProjectSortOption.newest, currentSort, scheme),
        _buildSortMenuItem('Price: Low to High', ProjectSortOption.priceLowToHigh, currentSort, scheme),
        _buildSortMenuItem('Price: High to Low', ProjectSortOption.priceHighToLow, currentSort, scheme),
      ],
    ).then((value) {
      if (value != null) {
        ref.read(projectSortOptionProvider.notifier).state = value;
      }
    });
  }

  PopupMenuItem<ProjectSortOption> _buildSortMenuItem(
    String label,
    ProjectSortOption option,
    ProjectSortOption current,
    ColorScheme scheme,
  ) {
    return PopupMenuItem<ProjectSortOption>(
      value: option,
      child: Row(
        children: [
          if (option == current)
            Icon(Icons.check, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }

  String _sortLabel(ProjectSortOption option) {
    switch (option) {
      case ProjectSortOption.newest:
        return 'Newest';
      case ProjectSortOption.priceLowToHigh:
        return 'Price ↑';
      case ProjectSortOption.priceHighToLow:
        return 'Price ↓';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(ownerStatusProvider);
    final scheme = Theme.of(context).colorScheme;
    final filterCount = _getActiveFilterCount();
    final filteredAsync = ref.watch(filteredProjectsProvider);
    final category = ref.watch(selectedCategoryProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final sortOption = ref.watch(projectSortOptionProvider);

    final projectCount = filteredAsync.valueOrNull?.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore'),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        actions: [
          if (isOwner) OwnerUploadButton(),
          IconButton(
            icon: const Icon(Icons.bookmark_border),
            tooltip: 'Saved',
            onPressed: () => context.push('/saved-projects'),
          ),
          IconButton(
            icon: const Icon(Icons.shopping_bag_outlined),
            tooltip: 'My purchases',
            onPressed: () => context.push('/my-purchases'),
          ),
          NotificationBell(),
        ],
      ),
      body: Column(
        children: [
          // Search row + filter icon button with badge
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search projects...',
                      prefixIcon: Icon(Icons.search_rounded, color: scheme.primary),
                      suffixIcon: searchQuery.isNotEmpty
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
                const SizedBox(width: 8),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.tune),
                        tooltip: 'Filters',
                        onPressed: () => _showFilterSheet(context),
                      ),
                      if (filterCount > 0)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              shape: BoxShape.circle,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            child: Text(
                              '$filterCount',
                              style: TextStyle(
                                color: scheme.onPrimary,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          CollectionCatChips(),
          const SizedBox(height: 8),
          // N projects line + active filter chips + Clear all + Sort control
          if (filterCount > 0 || searchQuery.isNotEmpty || category != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Text(
                    '$projectCount projects',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  // Sort control on the right side
                  InkWell(
                    onTap: () => _showSortMenu(context, scheme),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Sort: ${_sortLabel(sortOption)}',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurface,
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      _searchController.clear();
                      ref.read(searchQueryProvider.notifier).state = '';
                      ref.read(selectedCategoryProvider.notifier).state = null;
                      ref.read(projectPriceRangeProvider.notifier).state = null;
                      ref.read(onlyAvailableProvider.notifier).state = false;
                      ref.read(projectSortOptionProvider.notifier).state = ProjectSortOption.newest;
                    },
                    child: const Text('Clear all'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: CollectionTab(embedded: true),
          ),
        ],
      ),
    );
  }
}

class _FilterBottomSheet extends ConsumerStatefulWidget {
  const _FilterBottomSheet();

  @override
  ConsumerState<_FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends ConsumerState<_FilterBottomSheet> {
  late RangeValues? _priceRange;
  late bool _onlyAvailable;
  late String? _selectedBucketLabel;

  @override
  void initState() {
    super.initState();
    final bounds = ref.read(projectPriceBoundsProvider);
    _priceRange = ref.read(projectPriceRangeProvider) ?? RangeValues(bounds.$1, bounds.$2);
    _onlyAvailable = ref.read(onlyAvailableProvider);
    _selectedBucketLabel = null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buckets = ref.watch(priceBucketsProvider);

    // Compute preview count based on current state
    final visibleAsync = ref.watch(visibleProjectsProvider);
    final category = ref.watch(selectedCategoryProvider);
    final query = ref.watch(searchQueryProvider).trim().toLowerCase();

    int previewCount = visibleAsync.whenData((projects) {
      var r = projects;
      if (category != null) {
        final group = categoryFilterGroups[category] ?? [category];
        r = r.where((p) => group.contains(p.category)).toList();
      }
      if (query.isNotEmpty) {
        r = r.where((p) =>
            p.title.toLowerCase().contains(query) ||
            p.category.toLowerCase().contains(query) ||
            p.projectType.toLowerCase().contains(query) ||
            p.shortDescription.toLowerCase().contains(query) ||
            p.technologies.any((t) => t.toLowerCase().contains(query))).toList();
      }
      if (_priceRange != null) {
        r = r.where((p) => p.price >= _priceRange!.start && p.price <= _priceRange!.end).toList();
      }
      if (_onlyAvailable) {
        r = r.where((p) => p.available).toList();
      }
      return r.length;
    }).valueOrNull ?? 0;

    // Filter out empty buckets
    final nonEmptyBuckets = buckets.where((bucket) {
      final label = bucket.$1;
      // Label format: "Under ₹X (N)" or "₹X - ₹Y (N)" or "₹X & above (N)"
      final match = RegExp(r'\((\d+)\)$').firstMatch(label);
      final count = int.tryParse(match?.group(1) ?? '0') ?? 0;
      return count > 0;
    }).toList();

    // Hide price section if fewer than 2 non-empty buckets
    final showPriceSection = nonEmptyBuckets.length >= 2;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title row
              Row(
                children: [
                  Text(
                    'Filters',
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
              const SizedBox(height: 12),
              // Price section (when shown)
              if (showPriceSection) ...[
                Text('Price', style: TextStyle(fontWeight: FontWeight.bold, color: scheme.onSurface)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    // Any price chip
                    InkWell(
                      onTap: () => setState(() => _selectedBucketLabel = null),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          border: Border.all(color: _selectedBucketLabel == null ? scheme.primary : scheme.outline),
                          borderRadius: BorderRadius.circular(20),
                          color: _selectedBucketLabel == null ? scheme.primaryContainer : null,
                        ),
                        child: Center(
                          child: Text(
                            'Any price',
                            style: TextStyle(
                              fontSize: 14,
                              color: _selectedBucketLabel == null ? scheme.onPrimaryContainer : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Bucket chips
                    ...nonEmptyBuckets.map((bucket) {
                      final isSelected = _selectedBucketLabel == bucket.$1;
                      return InkWell(
                        onTap: () => setState(() => _selectedBucketLabel = isSelected ? null : bucket.$1),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            border: Border.all(color: isSelected ? scheme.primary : scheme.outline),
                            borderRadius: BorderRadius.circular(20),
                            color: isSelected ? scheme.primaryContainer : null,
                          ),
                          child: Center(
                            child: Text(
                              bucket.$1,
                              style: TextStyle(
                                fontSize: 14,
                                color: isSelected ? scheme.onPrimaryContainer : scheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              // Availability section
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Only available projects',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          'Hide unavailable projects',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _onlyAvailable,
                    onChanged: (val) => setState(() => _onlyAvailable = val),
                    activeColor: scheme.primary,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // Buttons
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _priceRange = null;
                            _selectedBucketLabel = null;
                            _onlyAvailable = false;
                          });
                        },
                        child: const Text('Reset'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: () {
                          // Convert selected bucket label back to price range
                          if (_selectedBucketLabel != null) {
                            final bucket = buckets.firstWhere(
                              (b) => b.$1 == _selectedBucketLabel,
                              orElse: () => ('', 0.0, 0.0),
                            );
                            _priceRange = RangeValues(bucket.$2, bucket.$3 == double.infinity
                                ? bucket.$2 + 1000
                                : bucket.$3);
                          } else {
                            _priceRange = null;
                          }
                          ref.read(projectPriceRangeProvider.notifier).state = _priceRange;
                          ref.read(onlyAvailableProvider.notifier).state = _onlyAvailable;
                          Navigator.of(context).pop();
                        },
                        child: Text('Show $previewCount projects'),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
