import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/project_constants.dart';
import '../models/project.dart';
import '../repository/project_repository.dart';

export '../repository/project_repository.dart';

final authStateProvider = StreamProvider<User?>((ref) {
  return FirebaseAuth.instance.authStateChanges();
});

final userStatusProvider = Provider<bool>((ref) {
  return ref.watch(authStateProvider).valueOrNull != null;
});

/// UI-only hint used to show/hide the Upload button and the owner card menu.
/// Real enforcement lives in the Firestore rules and the OWNER_EMAILS secret.
final ownerStatusProvider = Provider<bool>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final email = user?.email?.trim().toLowerCase();
  // Trimmed as well as lower-cased, so a stray space from the provider cannot
  // silently hide the owner UI.
  return email != null && ownerEmails.contains(email);
});

final searchQueryProvider = StateProvider<String>((ref) => '');

/// null means "All".
final selectedCategoryProvider = StateProvider<String?>((ref) => null);

final projectDetailProvider = StreamProvider.family<Project?, String>((
  ref,
  projectId,
) {
  return ref.read(projectRepositoryProvider).watchProject(projectId);
});

/// Students: only published projects, sorted client-side (no orderBy, so no
/// composite index is needed).
///
/// GATED ON AUTH. The `projects` read rule denies `request.auth == null`, so a
/// query that starts before Firebase Auth has restored a session fails with
/// PERMISSION_DENIED — and a Firestore `snapshots()` error is terminal, so the
/// whole grid would sit on "Could not load projects" until a manual Retry even
/// after sign-in. Watching [userStatusProvider] means the provider re-runs the
/// moment auth resolves, so the pre-auth window shows the skeleton instead of
/// caching an error.
final publishedProjectsProvider = StreamProvider<List<Project>>((ref) {
  if (!ref.watch(userStatusProvider)) return Stream.value(const <Project>[]);
  return ref.read(projectRepositoryProvider).watchPublished();
});

/// Owner: everything they created, including drafts.
final ownerProjectsProvider = StreamProvider<List<Project>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null || !ref.watch(ownerStatusProvider)) {
    return Stream.value(const <Project>[]);
  }
  return ref.read(projectRepositoryProvider).watchAllForOwner(uid: user.uid);
});

/// Saved project ids for the signed-in user, persisted in Firestore.
final savedProjectIdsProvider = StreamProvider<Set<String>>((ref) {
  if (!ref.watch(userStatusProvider)) return Stream.value(<String>{});
  return ref.read(projectRepositoryProvider).watchSavedIds();
});

final savedProjectProvider = StreamProvider.family<bool, String>((
  ref,
  projectId,
) {
  if (!ref.watch(userStatusProvider)) return Stream.value(false);
  return ref.read(projectRepositoryProvider).watchSaved(projectId);
});

/// Projects to render in the grid: published for everyone, plus the owner's
/// own drafts (with a Draft badge) when signed in as the owner.
///
/// While Firebase Auth is still restoring a session this reports `loading`,
/// not an error and not "no projects": the grid must show its skeleton
/// immediately on open (the acceptance requirement) rather than flashing the
/// empty state or a load error before auth is ready.
final visibleProjectsProvider = Provider<AsyncValue<List<Project>>>((ref) {
  if (!ref.watch(userStatusProvider)) {
    return AsyncValue<List<Project>>.loading();
  }

  final isOwner = ref.watch(ownerStatusProvider);
  final published = ref.watch(publishedProjectsProvider);

  if (!isOwner) return published;

  return published.whenData((items) {
    final ownerAsync = ref.watch(ownerProjectsProvider);
    final drafts = ownerAsync.valueOrNull ?? const <Project>[];
    final byId = <String, Project>{for (final p in items) p.id: p};
    for (final d in drafts) {
      byId[d.id] = d;
    }
    final merged = byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return merged;
  });
});

enum ProjectSortOption { newest, priceLowToHigh, priceHighToLow }

final projectPriceRangeProvider = StateProvider<RangeValues?>((ref) => null);
final projectSortOptionProvider = StateProvider<ProjectSortOption>((ref) => ProjectSortOption.newest);
/// Nullable min price filter (null = no lower bound).
final projectPriceMinProvider = StateProvider<int?>((ref) => null);
/// Nullable max price filter (null = no upper bound).
final projectPriceMaxProvider = StateProvider<int?>((ref) => null);
final onlyAvailableProvider = StateProvider<bool>((ref) => false);

/// Price bounds computed from visible projects for UI helper text.
final projectPriceBoundsProvider = Provider<(double, double)>((ref) {
  final visible = ref.watch(visibleProjectsProvider).valueOrNull ?? [];
  if (visible.isEmpty) return (0.0, 1000.0);
  double minP = visible.first.price.toDouble();
  double maxP = visible.first.price.toDouble();
  for (final p in visible) {
    if (p.price < minP) minP = p.price.toDouble();
    if (p.price > maxP) maxP = p.price.toDouble();
  }
  if (minP == maxP) {
    maxP = minP + 500.0;
  }
  return (minP, maxP);
});

final availableTechnologiesProvider = Provider<List<String>>((ref) {
  final visible = ref.watch(visibleProjectsProvider).valueOrNull ?? [];
  final counts = <String, int>{};
  for (final p in visible) {
    for (final t in p.technologies) {
      final trimmed = t.trim();
      if (trimmed.isNotEmpty) {
        counts[trimmed] = (counts[trimmed] ?? 0) + 1;
      }
    }
  }
  final sorted = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return sorted.take(12).toList();
});

/// Search + category + filters + sort applied on top of the visible list.
final filteredProjectsProvider = Provider<AsyncValue<List<Project>>>((ref) {
  final visible = ref.watch(visibleProjectsProvider);
  final query = ref.watch(searchQueryProvider).trim().toLowerCase();
  final category = ref.watch(selectedCategoryProvider);
  final priceMin = ref.watch(projectPriceMinProvider);
  final priceMax = ref.watch(projectPriceMaxProvider);
  final sortOption = ref.watch(projectSortOptionProvider);
  final onlyAvailable = ref.watch(onlyAvailableProvider);

  return visible.whenData((projects) {
    var result = projects;

    if (category != null) {
      final group = categoryFilterGroups[category] ?? [category];
      result = result.where((p) => group.contains(p.category)).toList();
    }

    if (query.isNotEmpty) {
      result = result.where((p) {
        return p.title.toLowerCase().contains(query) ||
            p.category.toLowerCase().contains(query) ||
            p.projectType.toLowerCase().contains(query) ||
            p.shortDescription.toLowerCase().contains(query) ||
            p.technologies.any((t) => t.toLowerCase().contains(query));
      }).toList();
    }

    if (priceMin != null) {
      result = result.where((p) => p.price >= priceMin).toList();
    }
    if (priceMax != null) {
      result = result.where((p) => p.price <= priceMax).toList();
    }

    if (onlyAvailable) {
      result = result.where((p) => p.available).toList();
    }

    // Sort
    result = List<Project>.from(result);
    switch (sortOption) {
      case ProjectSortOption.newest:
        result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case ProjectSortOption.priceLowToHigh:
        result.sort((a, b) => a.price.compareTo(b.price));
        break;
      case ProjectSortOption.priceHighToLow:
        result.sort((a, b) => b.price.compareTo(a.price));
        break;
    }

    return result;
  });
});
