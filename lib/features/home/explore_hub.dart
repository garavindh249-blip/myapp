import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/project_constants.dart';
import '../../core/theme/app_theme.dart';
import '../collection/collection_tab.dart';
import '../collection/presentation/widgets/collection_cat_chips.dart';
import '../collection/presentation/widgets/collection_grid.dart';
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
    count += ref.read(selectedTechnologiesProvider).length;
    if (ref.read(onlyAvailableProvider)) count++;
    if (ref.read(projectSortOptionProvider) != ProjectSortOption.newest) count++;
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

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(ownerStatusProvider);
    final scheme = Theme.of(context).colorScheme;
    final activeCount = ref.watch(selectedCategoryProvider) != null ||
            ref.watch(projectPriceRangeProvider) != null ||
            ref.watch(selectedTechnologiesProvider).isNotEmpty ||
            ref.watch(onlyAvailableProvider) ||
            ref.watch(projectSortOptionProvider) != ProjectSortOption.newest
        ? 1
        : 0; // or exact count
    final filterCount = _getActiveFilterCount();
    final filteredAsync = ref.watch(filteredProjectsProvider);
    final category = ref.watch(selectedCategoryProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final priceRange = ref.watch(projectPriceRangeProvider);
    final techSet = ref.watch(selectedTechnologiesProvider);
    final onlyAvailable = ref.watch(onlyAvailableProvider);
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
          // N projects line + active filter chips + Clear all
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
                  TextButton(
                    onPressed: () {
                      _searchController.clear();
                      ref.read(searchQueryProvider.notifier).state = '';
                      ref.read(selectedCategoryProvider.notifier).state = null;
                      ref.read(projectPriceRangeProvider.notifier).state = null;
                      ref.read(selectedTechnologiesProvider.notifier).state = {};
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
  late ProjectSortOption _sort;
  late RangeValues? _priceRange;
  late Set<String> _techs;
  late bool _onlyAvailable;

  @override
  void initState() {
    super.initState();
    _sort = ref.read(projectSortOptionProvider);
    final bounds = ref.read(projectPriceBoundsProvider);
    _priceRange = ref.read(projectPriceRangeProvider) ?? RangeValues(bounds.$1, bounds.$2);
    _techs = Set.from(ref.read(selectedTechnologiesProvider));
    _onlyAvailable = ref.read(onlyAvailableProvider);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bounds = ref.watch(projectPriceBoundsProvider);
    final availableTechs = ref.watch(availableTechnologiesProvider);
    final currentRange = _priceRange ?? RangeValues(bounds.$1, bounds.$2);

    // Compute preview count based on temporary state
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
            p.shortDescription.toLowerCase().contains(query)).toList();
      }
      if (_priceRange != null) {
        r = r.where((p) => p.price >= _priceRange!.start && p.price <= _priceRange!.end).toList();
      }
      if (_techs.isNotEmpty) {
        r = r.where((p) => p.technologies.any((t) => _techs.contains(t.trim()))).toList();
      }
      if (_onlyAvailable) {
        r = r.where((p) => p.available).toList();
      }
      return r.length;
    }).valueOrNull ?? 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'Filter & Sort',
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
            // Sort by
            Text('Sort by', style: TextStyle(fontWeight: FontWeight.bold, color: scheme.onSurface)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Newest'),
                  selected: _sort == ProjectSortOption.newest,
                  onSelected: (selected) => setState(() => _sort = ProjectSortOption.newest),
                ),
                ChoiceChip(
                  label: const Text('Price: Low to High'),
                  selected: _sort == ProjectSortOption.priceLowToHigh,
                  onSelected: (selected) => setState(() => _sort = ProjectSortOption.priceLowToHigh),
                ),
                ChoiceChip(
                  label: const Text('Price: High to Low'),
                  selected: _sort == ProjectSortOption.priceHighToLow,
                  onSelected: (selected) => setState(() => _sort = ProjectSortOption.priceHighToLow),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Price range
            Text('Price Range: ₹${currentRange.start.round()} - ₹${currentRange.end.round()}',
                style: TextStyle(fontWeight: FontWeight.bold, color: scheme.onSurface)),
            RangeSlider(
              values: currentRange,
              min: bounds.$1,
              max: bounds.$2 > bounds.$1 ? bounds.$2 : bounds.$1 + 100,
              divisions: 20,
              labels: RangeLabels(
                '₹${currentRange.start.round()}',
                '₹${currentRange.end.round()}',
              ),
              onChanged: (values) => setState(() => _priceRange = values),
            ),
            Wrap(
              spacing: 8,
              children: pricePresets.map((preset) {
                return ActionChip(
                  label: Text(preset.label),
                  onPressed: () {
                    setState(() {
                      _priceRange = RangeValues(preset.min, preset.max);
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            // Technology
            if (availableTechs.isNotEmpty) ...[
              Text('Technologies (Match any)',
                  style: TextStyle(fontWeight: FontWeight.bold, color: scheme.onSurface)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: availableTechs.map((tech) {
                  final selected = _techs.contains(tech);
                  return FilterChip(
                    label: Text(tech),
                    selected: selected,
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _techs.add(tech);
                        } else {
                          _techs.remove(tech);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],
            // Availability
            SwitchListTile(
              title: const Text('Only available projects'),
              value: _onlyAvailable,
              onChanged: (val) => setState(() => _onlyAvailable = val),
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 24),
            // Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _sort = ProjectSortOption.newest;
                        _priceRange = null;
                        _techs.clear();
                        _onlyAvailable = false;
                      });
                    },
                    child: const Text('Reset'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      ref.read(projectSortOptionProvider.notifier).state = _sort;
                      ref.read(projectPriceRangeProvider.notifier).state = _priceRange;
                      ref.read(selectedTechnologiesProvider.notifier).state = Set.from(_techs);
                      ref.read(onlyAvailableProvider.notifier).state = _onlyAvailable;
                      Navigator.of(context).pop();
                    },
                    child: Text('Show $previewCount projects'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
