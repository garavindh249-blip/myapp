import 'package:flutter/material.dart';

import '../../models/project.dart';
import 'project_card.dart';

class CollectionGrid extends StatelessWidget {
  final List<Project> projects;

  /// The list loaded fine but a search/category/domain/level/filter matched nothing.
  final bool noResults;

  /// The query itself failed.
  final bool loadError;

  final VoidCallback? onRetry;

  /// When [noResults] is true and this is provided, shows a "Clear filters"
  /// button in addition to / instead of the plain retry path.
  final VoidCallback? onClearFilters;

  const CollectionGrid({
    super.key,
    required this.projects,
    this.noResults = false,
    this.loadError = false,
    this.onRetry,
    this.onClearFilters,
  });

  @override
  Widget build(BuildContext context) {
    if (projects.isEmpty) {
      return _EmptyState(
        loadError: loadError,
        noResults: noResults,
        onRetry: onRetry,
        onClearFilters: onClearFilters,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final crossAxisCount = width >= 1600
            ? 6
            : width >= 1350
            ? 5
            : width >= 1050
            ? 4
            : width >= 700
            ? 3
            : 2;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        // Compute card width, image height, then add the text block height so
        // there is no wasted space under the price. Accepts at most ~8dp of
        // slack at textScale 1.0 on a 360dp screen with two columns.
        final gap = 12.0;
        final sidePad = 16.0;
        final cardW = (width - sidePad * 2 - gap * (crossAxisCount - 1)) /
            crossAxisCount;
        final imgH = (cardW - gap) * 10 / 16;
        final baseTextH = 78.0; // title x2 + metadata badges + price + padding at scale 1.0
        final textH = baseTextH * textScale.clamp(1.0, 2.0);
        final totalH = imgH + textH + 28.0; // extra padding inside card
        final mainAxisExtent = totalH + 12.0; // mainAxisSpacing
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          physics: const AlwaysScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            mainAxisExtent: mainAxisExtent,
          ),
          itemCount: projects.length,
          itemBuilder: (context, index) =>
              ProjectCard(project: projects[index]),
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  final bool loadError;
  final bool noResults;
  final VoidCallback? onRetry;
  final VoidCallback? onClearFilters;

  const _EmptyState({
    required this.loadError,
    required this.noResults,
    this.onRetry,
    this.onClearFilters,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, String title, String subtitle) = loadError
        ? (
            Icons.cloud_off_rounded,
            'Could not load projects',
            'Check your connection and try again.',
          )
        : noResults
        ? (
            Icons.search_off_rounded,
            'No projects match',
            'Try a different search, domain, type or level.',
          )
        : (
            Icons.collections_bookmark_outlined,
            'No projects yet',
            'Uploaded projects will appear here.',
          );

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(icon, size: 42, color: scheme.primary),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (noResults && onClearFilters != null) ...[
                      const SizedBox(height: 18),
                      FilledButton.tonalIcon(
                        onPressed: onClearFilters,
                        icon: const Icon(Icons.filter_alt_off_rounded),
                        label: const Text('Clear filters'),
                      ),
                    ] else if (loadError) ...[
                      const SizedBox(height: 18),
                      FilledButton.tonalIcon(
                        onPressed: onRetry ?? () {},
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
