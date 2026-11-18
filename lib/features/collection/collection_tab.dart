import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/project.dart';
import 'presentation/widgets/collection_cat_chips.dart';
import 'presentation/widgets/collection_grid.dart';
import 'presentation/widgets/collection_header.dart';
import 'presentation/widgets/skeleton_collection_grid.dart';
import 'providers/collection_providers.dart';

class CollectionTab extends ConsumerStatefulWidget {
  /// When true the tab is embedded in a hub, so it omits its own outer safe
  /// area/title actions and the hub supplies the app bar and top inset.
  final bool embedded;

  CollectionTab({super.key, this.embedded = false});

  @override
  ConsumerState<CollectionTab> createState() => _CollectionTabState();
}

class _CollectionTabState extends ConsumerState<CollectionTab> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// True when a search term or category is narrowing the list, which decides
  /// between the "no results" message and the plain empty state.
  bool _isFiltered(WidgetRef ref) {
    final query = ref.watch(searchQueryProvider);
    final category = ref.watch(selectedCategoryProvider);
    return query.isNotEmpty || category != null;
  }

  @override
  Widget build(BuildContext context) {
    final projectsAsync = ref.watch(filteredProjectsProvider);

    final content = RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(publishedProjectsProvider);
        ref.invalidate(ownerProjectsProvider);
        ref.invalidate(savedProjectIdsProvider);
      },
      child: widget.embedded
          ? _body(context, projectsAsync)
          : Column(
              children: [
                CollectionHeader(
                  searchController: _searchController,
                  embedded: widget.embedded,
                ),
                SizedBox(height: 12),
                CollectionCatChips(),
                SizedBox(height: 12),
                Expanded(child: _body(context, projectsAsync)),
              ],
            ),
    );

    if (widget.embedded) {
      // Hub owns the app bar/top inset; keep the content flush under it.
      return Scaffold(body: SafeArea(top: false, child: content));
    }

    return Scaffold(body: SafeArea(child: content));
  }

  Widget _body(BuildContext context, AsyncValue<List<Project>> asyncProjects) {
    // Loading: shimmer skeletons, no spinner.
    if (asyncProjects.isLoading) {
      return SkeletonCollectionGrid();
    }

    // Error: message + retry inside the grid area.
    if (asyncProjects.hasError) {
      return CollectionGrid(
        projects: [],
        loadError: true,
        onRetry: () {
          ref.invalidate(publishedProjectsProvider);
          ref.invalidate(ownerProjectsProvider);
        },
      );
    }

    final projects = asyncProjects.valueOrNull ?? const <Project>[];
    final filtered = _isFiltered(ref);

    return CollectionGrid(
      projects: projects,
      noResults: filtered && projects.isEmpty,
      onRetry: () {
        ref.invalidate(publishedProjectsProvider);
        ref.invalidate(ownerProjectsProvider);
      },
    );
  }
}
