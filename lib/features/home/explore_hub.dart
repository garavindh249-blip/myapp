import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/project_constants.dart';
import '../collection/collection_tab.dart';
import '../collection/presentation/widgets/domain_chips.dart';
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

  int _getActiveFilterCount(WidgetRef ref) {
    int count = 0;
    if (ref.watch(selectedDomainProvider) != null) count++;
    if (ref.watch(selectedCategoryProvider) != null) count++;
    if (ref.watch(selectedLevelProvider) != null) count++;
    if (ref.watch(projectPriceMinProvider) != null || ref.watch(projectPriceMaxProvider) != null) count++;
    return count;
  }

  void _showFilterSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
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
    final filterCount = _getActiveFilterCount(ref);
    final filteredAsync = ref.watch(filteredProjectsProvider);
    final category = ref.watch(selectedCategoryProvider);
    final domain = ref.watch(selectedDomainProvider);
    final level = ref.watch(selectedLevelProvider);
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
          // DOMAIN chip row
          const DomainChips(),
          const SizedBox(height: 8),
          // N projects line + Sort (Sort always visible)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    '$projectCount projects',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                // Sort control on the right side (always visible)
                InkWell(
                  onTap: () => _showSortMenu(context, scheme),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 95),
                          child: Text(
                            'Sort: ${_sortLabel(sortOption)}',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down, size: 18),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Removable active filter chips in a separate horizontally scrollable row (with Clear all first if filters active)
          if (filterCount > 0 || searchQuery.isNotEmpty || domain != null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              child: Row(
                children: [
                  ActionChip(
                    label: const Text('Clear all', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    avatar: const Icon(Icons.close, size: 14),
                    onPressed: () {
                      _searchController.clear();
                      ref.read(searchQueryProvider.notifier).state = '';
                      ref.read(selectedDomainProvider.notifier).state = null;
                      ref.read(selectedCategoryProvider.notifier).state = null;
                      ref.read(selectedLevelProvider.notifier).state = null;
                      ref.read(projectPriceMinProvider.notifier).state = null;
                      ref.read(projectPriceMaxProvider.notifier).state = null;
                      ref.read(projectSortOptionProvider.notifier).state = ProjectSortOption.newest;
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 6),
                  if (searchQuery.isNotEmpty) ...[
                    _Chip(label: 'Search: $searchQuery', onRemove: () {
                      _searchController.clear();
                      ref.read(searchQueryProvider.notifier).state = '';
                    }),
                    const SizedBox(width: 4),
                  ],
                  if (domain != null) ...[
                    _Chip(label: 'Domain: $domain', onRemove: () => ref.read(selectedDomainProvider.notifier).state = null),
                    const SizedBox(width: 4),
                  ],
                  if (category != null) ...[
                    _Chip(label: 'Type: ${projectCategoryLabel(category)}', onRemove: () => ref.read(selectedCategoryProvider.notifier).state = null),
                    const SizedBox(width: 4),
                  ],
                  if (level != null) ...[
                    _Chip(label: 'Level: $level', onRemove: () => ref.read(selectedLevelProvider.notifier).state = null),
                    const SizedBox(width: 4),
                  ],
                  if (priceMin != null || priceMax != null) ...[
                    _PriceFilterChip(priceMin: priceMin, priceMax: priceMax, scheme: scheme),
                  ],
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

class _Chip extends StatelessWidget {
  final String label;
  final VoidCallback onRemove;
  const _Chip({required this.label, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      avatar: const Icon(Icons.close, size: 14),
      onPressed: onRemove,
      visualDensity: VisualDensity.compact,
    );
  }
}

/// Shows an active price filter as a removable chip. Clears min/max on tap.
class _PriceFilterChip extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    return ActionChip(
      label: Text(_label, style: const TextStyle(fontSize: 12)),
      avatar: const Icon(Icons.close, size: 14),
      onPressed: () {
        ref.read(projectPriceMinProvider.notifier).state = null;
        ref.read(projectPriceMaxProvider.notifier).state = null;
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
  late String? _selectedType;
  late String? _selectedLevel;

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
    _selectedType = ref.read(selectedCategoryProvider);
    _selectedLevel = ref.read(selectedLevelProvider);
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
    final newMin = _minController.text.isEmpty ? null : int.tryParse(_minController.text);
    final newMax = _maxController.text.isEmpty ? null : int.tryParse(_maxController.text);

    setState(() {
      _priceMin = newMin;
      _priceMax = newMax;
    });

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), _updatePreviewCount);
  }

  void _updatePreviewCount() {
    final visibleAsync = ref.read(visibleProjectsProvider);
    final category = _selectedType;
    final level = _selectedLevel;
    final query = ref.read(searchQueryProvider).trim().toLowerCase();
    final minPrice = _priceMin;
    final maxPrice = _priceMax;

    final result = visibleAsync.whenData((projects) {
      var r = projects;
      final domain = ref.read(selectedDomainProvider);
      if (domain != null) {
        r = r.where((p) => p.domain == domain).toList();
      }
      if (category != null) {
        final group = categoryFilterGroups[category] ?? [category];
        r = r.where((p) => group.contains(p.category)).toList();
      }
      if (level != null) {
        r = r.where((p) => p.projectType == level).toList();
      }
      if (query.isNotEmpty) {
        r = r.where((p) =>
            p.title.toLowerCase().contains(query) ||
            p.category.toLowerCase().contains(query) ||
            p.projectType.toLowerCase().contains(query) ||
            p.domain.toLowerCase().contains(query) ||
            p.shortDescription.toLowerCase().contains(query) ||
            p.technologies.any((t) => t.toLowerCase().contains(query))).toList();
      }
      if (minPrice != null) {
        r = r.where((p) => p.price >= minPrice).toList();
      }
      if (maxPrice != null) {
        r = r.where((p) => p.price <= maxPrice).toList();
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
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: "Filters" on left, TextButton "Reset" on right. No X icon button.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filters',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: scheme.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _priceMin = null;
                        _priceMax = null;
                        _selectedType = null;
                        _selectedLevel = null;
                        _minController.clear();
                        _maxController.clear();
                      });
                    },
                    child: const Text('Reset'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Scrollable content
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Type section
                    Text('Type', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: scheme.onSurface)),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _FilterChipTile(
                            label: 'All types',
                            selected: _selectedType == null,
                            onTap: () {
                              setState(() => _selectedType = null);
                              _updatePreviewCount();
                            },
                          ),
                          ...projectCategories.map((c) => _FilterChipTile(
                            label: projectCategoryLabel(c),
                            selected: _selectedType == c,
                            onTap: () {
                              setState(() => _selectedType = c);
                              _updatePreviewCount();
                            },
                          )),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Level section
                    Text('Level', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: scheme.onSurface)),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _FilterChipTile(
                            label: 'All levels',
                            selected: _selectedLevel == null,
                            onTap: () {
                              setState(() => _selectedLevel = null);
                              _updatePreviewCount();
                            },
                          ),
                          ...projectTypes.map((t) => _FilterChipTile(
                            label: t,
                            selected: _selectedLevel == t,
                            onTap: () {
                              setState(() => _selectedLevel = t);
                              _updatePreviewCount();
                            },
                          )),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Price section
                    Text('Price', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: scheme.onSurface)),
                    const SizedBox(height: 8),
                    Column(
                      children: [
                        TextFormField(
                          controller: _minController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: false),
                          decoration: const InputDecoration(
                            labelText: 'Min ₹',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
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
                      ],
                    ),
                    if (bounds.$1 < bounds.$2)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Projects here: ₹${bounds.$1.round()} - ₹${bounds.$2.round()}',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            // Pinned footer with viewPadding bottom extra padding
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: (_priceMin != null && _priceMax != null && _priceMin! > _priceMax!)
                      ? null
                      : () {
                          final minVal = _minController.text.isEmpty ? null : int.tryParse(_minController.text);
                          final maxVal = _maxController.text.isEmpty ? null : int.tryParse(_maxController.text);

                          ref.read(projectPriceMinProvider.notifier).state = minVal;
                          ref.read(projectPriceMaxProvider.notifier).state = maxVal;
                          ref.read(selectedCategoryProvider.notifier).state = _selectedType;
                          ref.read(selectedLevelProvider.notifier).state = _selectedLevel;
                          Navigator.of(context).pop();
                        },
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_previewCount == 0 ? 'No projects match' : 'Show $_previewCount projects'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterChipTile({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilterChip(
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? scheme.onPrimary : scheme.onSurface,
        ),
      ),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: scheme.primary,
      backgroundColor: scheme.surface,
      side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      visualDensity: VisualDensity.standard,
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}
