import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/project_constants.dart';
import '../collection/collection_tab.dart';
import '../collection/presentation/widgets/collection_cat_chips.dart';
import '../collection/presentation/widgets/owner_upload_button.dart';
import '../collection/providers/collection_providers.dart';
import '../notifications/presentation/widgets/notification_bell.dart';
import '../payments/providers/purchases_providers.dart';

/// Tab 1: Explore.
class ExploreHub extends ConsumerStatefulWidget {
  const ExploreHub({super.key});

  @override
  ConsumerState<ExploreHub> createState() => _ExploreHubState();
}

class _ExploreHubState extends ConsumerState<ExploreHub> {
  final _searchController = TextEditingController();
  // Debounce timer for live preview count
  Timer? _previewDebounce;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    ref.read(searchQueryProvider.notifier).state = _searchController.text.trim();
  }

  int _getActiveFilterCount() {
    int count = 0;
    if (ref.read(selectedCategoryProvider) != null) count++;
    if (ref.read(projectPriceMinProvider) != null || ref.read(projectPriceMaxProvider) != null) count++;
    if (ref.read(onlyAvailableProvider)) count++;
    if (ref.read(hideBoughtProjectsProvider)) count++;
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
    final priceMin = ref.watch(projectPriceMinProvider);
    final priceMax = ref.watch(projectPriceMaxProvider);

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
                      hintText: 'Search projects or tech (PHP, React)...',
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
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    maxLines: 1,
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
                  // Active price filter chip
                  if (priceMin != null || priceMax != null) ...[
                    _PriceFilterChip(priceMin: priceMin, priceMax: priceMax, scheme: scheme),
                    const SizedBox(width: 4),
                  ],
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
                      ref.read(projectPriceMinProvider.notifier).state = null;
                      ref.read(projectPriceMaxProvider.notifier).state = null;
                      ref.read(onlyAvailableProvider.notifier).state = false;
                      ref.read(hideBoughtProjectsProvider.notifier).state = false;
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

/// Shows an active price filter as a removable chip.
class _PriceFilterChip extends StatelessWidget {
  final int? priceMin;
  final int? priceMax;
  final ColorScheme scheme;

  const _PriceFilterChip({required this.priceMin, required this.priceMax, required this.scheme});

  String get _label {
    if (priceMin != null && priceMax != null) return '₹$priceMin - ₹$priceMax';
    if (priceMin != null) return 'From ₹$priceMin';
    if (priceMax != null) return 'Up to ₹$priceMax';
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(_label, style: const TextStyle(fontSize: 12)),
      avatar: const Icon(Icons.close, size: 14),
      onPressed: () {
        // Cleared via parent's clear-all handler when clicked
        debugPrint('Price filter chip tapped');
      },
      visualDensity: VisualDensity.compact,
    );
  }
}

class _FilterBottomSheet extends ConsumerStatefulWidget {
  const _FilterBottomSheet();

  @override
  ConsumerState<_FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends ConsumerState<_FilterBottomSheet> {
  late int? _priceMin;
  late int? _priceMax;
  late bool _onlyAvailable;
  late bool _hideBought;

  // Controllers for text input
  final _minController = TextEditingController();
  final _maxController = TextEditingController();

  // Debounce timer for live preview
  Timer? _debounceTimer;
  int _previewCount = 0;

  @override
  void initState() {
    super.initState();
    _priceMin = ref.read(projectPriceMinProvider);
    _priceMax = ref.read(projectPriceMaxProvider);
    _onlyAvailable = ref.read(onlyAvailableProvider);
    _hideBought = ref.read(hideBoughtProjectsProvider);
    _minController.text = _priceMin?.toString() ?? '';
    _minController.addListener(_onPriceChanged);
    _maxController.text = _priceMax?.toString() ?? '';
    _maxController.addListener(_onPriceChanged);

    _updatePreviewCount();
  }

  @override
  void dispose() {
    _minController.removeListener(_onPriceChanged);
    _maxController.removeListener(_onPriceChanged);
    _minController.dispose();
    _maxController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _onPriceChanged() {
    // Update state from controllers
    final newMin = _minController.text.isEmpty ? null : int.tryParse(_minController.text);
    final newMax = _maxController.text.isEmpty ? null : int.tryParse(_maxController.text);

    setState(() {
      _priceMin = newMin;
      _priceMax = newMax;
    });

    // Debounce the preview count update
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), _updatePreviewCount);
  }

  void _updatePreviewCount() {
    final visibleAsync = ref.read(visibleProjectsProvider);
    final category = ref.read(selectedCategoryProvider);
    final query = ref.read(searchQueryProvider).trim().toLowerCase();
    final onlyAvailable = _onlyAvailable;
    final hideBought = _hideBought;
    final minPrice = _priceMin;
    final maxPrice = _priceMax;

    final result = visibleAsync.whenData((projects) {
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
      if (minPrice != null) {
        r = r.where((p) => p.price >= minPrice).toList();
      }
      if (maxPrice != null) {
        r = r.where((p) => p.price <= maxPrice).toList();
      }
      if (onlyAvailable) {
        r = r.where((p) => p.available).toList();
      }
      if (hideBought) {
        final purchasedIds = ref.read(myPurchasedProjectIdsProvider);
        r = r.where((p) => !purchasedIds.contains(p.id)).toList();
      }
      return r.length;
    }).valueOrNull ?? 0;

    setState(() {
      _previewCount = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bounds = ref.watch(projectPriceBoundsProvider);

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
              const SizedBox(height: 16),

              // Price section
              Text('Price', style: TextStyle(fontWeight: FontWeight.bold, color: scheme.onSurface)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _minController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: false),
                      decoration: InputDecoration(
                        labelText: 'Min ₹',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _maxController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: false),
                      decoration: InputDecoration(
                        labelText: 'Max ₹',
                        border: const OutlineInputBorder(),
                        isDense: true,
                        errorText: _priceMin != null && _priceMax != null && _priceMin! > _priceMax!
                            ? 'Min is higher than Max'
                            : null,
                      ),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                  ),
                ],
              ),
              // Helper text
              if (bounds.$1 < bounds.$2)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Projects here: ₹${bounds.$1.round()} - ₹${bounds.$2.round()}',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                ),
              if (_priceMin != null && _priceMax != null && _priceMin! > _priceMax!)
                const SizedBox(height: 4),

              const SizedBox(height: 16),

              // Availability toggle
              SwitchListTile(
                title: const Text('Only available projects'),
                subtitle: const Text('Hide unavailable projects'),
                value: _onlyAvailable,
                onChanged: (val) => setState(() => _onlyAvailable = val),
                contentPadding: EdgeInsets.zero,
              ),

              // Hide bought toggle
              SwitchListTile(
                title: const Text('Hide projects I\'ve bought'),
                subtitle: const Text('Exclude purchased projects from results'),
                value: _hideBought,
                onChanged: (val) => setState(() => _hideBought = val),
                contentPadding: EdgeInsets.zero,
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
                            _priceMin = null;
                            _priceMax = null;
                            _onlyAvailable = false;
                            _hideBought = false;
                            _minController.clear();
                            _maxController.clear();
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
                          // Apply filters
                          final minVal = _minController.text.isEmpty ? null : int.tryParse(_minController.text);
                          final maxVal = _maxController.text.isEmpty ? null : int.tryParse(_maxController.text);

                          ref.read(projectPriceMinProvider.notifier).state = minVal;
                          ref.read(projectPriceMaxProvider.notifier).state = maxVal;
                          ref.read(onlyAvailableProvider.notifier).state = _onlyAvailable;
                          ref.read(hideBoughtProjectsProvider.notifier).state = _hideBought;
                          Navigator.of(context).pop();
                        },
                        child: Text(_previewCount == 0 ? 'No projects match' : 'Show $_previewCount projects'),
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

final myPurchasedProjectIdsProvider = Provider<Set<String>>((ref) {
  final purchasesAsync = ref.watch(myPurchasesProvider);
  return purchasesAsync.whenData((purchases) {
    return purchases.map((p) => p.purchase.projectId).toSet();
  }).valueOrNull ?? const {};
});

/// Provider for whether to hide purchased projects in the filter.
final hideBoughtProjectsProvider = StateProvider<bool>((ref) => false);
