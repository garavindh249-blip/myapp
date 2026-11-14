import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../collection/presentation/widgets/collection_grid.dart';
import '../../../collection/presentation/widgets/skeleton_collection_grid.dart';
import '../../../collection/providers/collection_providers.dart';
import '../../data/profile_providers.dart';
import '../widgets/profile_state_views.dart';

/// Every project the signed-in user has hearted, as the same cards the
/// Collection grid uses.
///
/// Unsave is instant: tapping the heart deletes `users/{uid}/saved/{id}`, the
/// watched id set changes, and this page re-renders without a manual refresh.
class SavedProjectsPage extends ConsumerWidget {
  /// When true the page is embedded in a hub, so its own app bar is hidden and
  /// the hub supplies the title and top safe area.
  final bool embedded;

  SavedProjectsPage({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final savedAsync = ref.watch(savedProjectsProvider);
    final savedCount = ref.watch(savedProjectIdsProvider).valueOrNull?.length;

    final content = RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(savedProjectsProvider);
        ref.invalidate(savedProjectIdsProvider);
      },
      child: savedAsync.when(
        loading: () => SkeletonCollectionGrid(),

        error: (error, _) => ProfileErrorView(
          message: 'Could not load your saved projects',
          onRetry: () => ref.invalidate(savedProjectsProvider),
        ),

        data: (projects) {
          if (projects.isEmpty) {
            // "Nothing saved" and "everything you saved is gone" are the
            // same screen here, but the wording adapts to a non-zero count
            // so a deleted project is not silently confusing.
            final hadSaved = (savedCount ?? 0) > 0;
            return ProfileEmptyView(
              icon: Icons.bookmark_border,
              title: hadSaved
                  ? 'No saved projects to show'
                  : 'No saved projects yet',
              subtitle: hadSaved
                  ? 'Some saved projects are no longer available. Save projects again from Collection to tidy up.'
                  : 'Save projects from Collection to find them here.',
              action: OutlinedButton.icon(
                onPressed: () => context.go('/collection'),
                icon: Icon(Icons.collections_bookmark_outlined),
                label: Text('Browse projects'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.primary,
                  side: BorderSide(color: Theme.of(context).colorScheme.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            );
          }

          return CollectionGrid(projects: projects);
        },
      ),
    );

    return Scaffold(
      appBar: embedded ? null : ProfileAppBar(title: 'Saved Projects'),
      body: embedded ? SafeArea(child: content) : content,
    );
  }
}
