import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../collection/presentation/widgets/collection_grid.dart';
import '../../../collection/presentation/widgets/skeleton_collection_grid.dart';
import '../../../collection/providers/collection_providers.dart'
    hide authStateProvider;
import '../../../auth/auth_controller.dart' show authStateProvider;
import '../../../../core/auth/auth_guard.dart';
import '../../data/profile_providers.dart';
import '../../../../core/router/app_router.dart';
import '../widgets/profile_state_views.dart';

class SavedProjectsPage extends ConsumerStatefulWidget {
  final bool embedded;

  SavedProjectsPage({super.key, this.embedded = false});

  @override
  ConsumerState<SavedProjectsPage> createState() => _SavedProjectsPageState();
}

class _SavedProjectsPageState extends ConsumerState<SavedProjectsPage> {
  final _searchController = TextEditingController();
  String _localQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() => _localQuery = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Guests may open this page; it simply has nothing personal to show yet.
    // Login is requested from the button here, never as a redirect.
    final user = ref.watch(authStateProvider).valueOrNull;
    if (user == null) {
      return Scaffold(
        appBar: widget.embedded ? null : ProfileAppBar(title: 'Saved Projects'),
        body: SafeArea(
          child: ProfileEmptyView(
            icon: Icons.bookmark_border,
            title: 'Log in to save projects',
            subtitle:
                'Saved projects are kept with your account. Log in to build '
                'your own list, or keep browsing as a guest.',
            action: FilledButton.icon(
              onPressed: () => executeWithAuth(
                ref: ref,
                context: context,
                type: ProtectedActionType.signIn,
                onAuthenticated: () {},
              ),
              icon: const Icon(Icons.login, size: 18),
              label: const Text('Log in'),
            ),
          ),
        ),
      );
    }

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
          final filtered = _localQuery.isEmpty
              ? projects
              : projects.where((p) => p.title.toLowerCase().contains(_localQuery)).toList();

          if (projects.isEmpty) {
            final hadSaved = (savedCount ?? 0) > 0;
            return ProfileEmptyView(
              icon: Icons.bookmark_border,
              title: hadSaved ? 'No saved projects to show' : 'No saved projects yet',
              subtitle: hadSaved
                  ? 'Some saved projects are no longer available. Save projects again from Collection to tidy up.'
                  : 'Save projects from Collection to find them here.',
              action: OutlinedButton.icon(
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  ref.read(homeTabIndexProvider.notifier).state = 0;
                  context.go('/home');
                },
                icon: Icon(Icons.collections_bookmark_outlined),
                label: Text('Browse projects'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.primary,
                  side: BorderSide(color: scheme.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            );
          }

          if (filtered.isEmpty && _localQuery.isNotEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('No saved projects match "$_localQuery"'),
              ),
            );
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search saved...',
                    prefixIcon: Icon(Icons.search_rounded, color: scheme.primary),
                    suffixIcon: _localQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () => _searchController.clear(),
                          )
                        : null,
                    isDense: true,
                  ),
                ),
              ),
              Expanded(
                child: CollectionGrid(
                  projects: filtered,
                  noResults: _localQuery.isNotEmpty && filtered.isEmpty,
                ),
              ),
            ],
          );
        },
      ),
    );

    return Scaffold(
      appBar: widget.embedded ? null : ProfileAppBar(title: 'Saved Projects'),
      body: widget.embedded ? SafeArea(child: content) : content,
    );
  }
}
