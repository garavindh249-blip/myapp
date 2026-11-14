import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../collection/models/project.dart';
import '../../collection/providers/collection_providers.dart';

/// Projects the signed-in user has hearted, newest first.
///
/// Watching [savedProjectIdsProvider] is what makes unsaving instant: removing
/// a heart deletes `users/{uid}/saved/{projectId}`, the id set changes, and
/// this provider re-runs without any manual refresh.
///
/// Deliberately a `FutureProvider`, not a `StreamProvider`: an `AsyncValue`
/// cannot wrap a bare `Future` as the plain `StreamProvider` transform
/// suggests, and the loading/error states are what the UI needs here anyway.
///
/// Costs one `get()` per saved id (N+1 reads). Fine for a student's handful of
/// saves and it avoids a composite Firestore index.
final savedProjectsProvider = FutureProvider.autoDispose<List<Project>>((
  ref,
) async {
  final idsAsync = ref.watch(savedProjectIdsProvider);

  // Riverpod re-runs this provider whenever the watched id set changes, so the
  // page never needs a manual refresh after a heart is removed.
  final ids = idsAsync.valueOrNull ?? const <String>{};
  if (ids.isEmpty) return const <Project>[];

  final firestore = ref.watch(firestoreProvider);
  final isOwner = ref.watch(ownerStatusProvider);

  final projects = await Future.wait(
    ids.map((id) async {
      try {
        final doc = await firestore.collection('projects').doc(id).get();

        // The project was deleted after it was saved.
        if (!doc.exists) return null;

        final project = Project.fromFirestore(doc);

        // Students only ever see published projects. The owner may see their
        // own drafts here, matching the Collection tab.
        if (!isOwner && !project.published) return null;

        return project;
      } catch (_) {
        // One unreadable project must not empty the whole page.
        return null;
      }
    }),
  );

  final result = projects.whereType<Project>().toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return result;
});
