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

/// null means "All". Type filter (Template / Web / Android) — lives in the
/// filter sheet, not the chip row.
final selectedCategoryProvider = StateProvider<String?>((ref) => null);

/// null means "All". Domain chip row under the search bar.
final selectedDomainProvider = StateProvider<String?>((ref) => null);

/// null means "All". Level = [projectTypes] (School / College / Mini / Final).
/// Single-select to match Type; keeps the badge count and clear chips simple.
final selectedLevelProvider = StateProvider<String?>((ref) => null);

/// Domains that currently have at least one visible project, in
/// [projectDomains] order (empty domains are omitted from the chip row).
final visibleDomainsProvider = Provider<List<String>>((ref) {
  final visible = ref.watch(visibleProjectsProvider).valueOrNull ?? const <Project>[];
  final present = <String>{};
  for (final p in visible) {
    present.add(p.domain);
  }
  return projectDomains.where(present.contains).toList(growable: false);
});

final projectDetailProvider = StreamProvider.family<Project?, String>((
  ref,
  projectId,
) {
  return ref.read(projectRepositoryProvider).watchProject(projectId);
});

/// Everyone: only published projects, sorted client-side (no orderBy, so no
/// composite index is needed).
///
/// GUESTS INCLUDED. The `projects` read rule allows `request.auth == null` to
/// read `published == true` documents, so an unauthenticated (guest) Explore
/// loads the public grid with no sign-in.
///
/// The provider watches [authStateProvider] — watch-only, no early-return gate
/// — so it re-subscribes the moment auth state resolves. That re-fetches the
/// stream if a pre-auth `PERMISSION_DENIED` snapshot was cached before a session
/// restored, instead of leaving the grid stuck on a terminal error. It is
/// deliberately NOT gated on [userStatusProvider]: that gate was the original
/// bug that left guests on an empty / eternally-loading grid.
final publishedProjectsProvider = StreamProvider<List<Project>>((ref) {
  ref.watch(authStateProvider);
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

/// Search + domain + type + level + filters + sort on top of the visible list.
final filteredProjectsProvider = Provider<AsyncValue<List<Project>>>((ref) {
  final visible = ref.watch(visibleProjectsProvider);
  final query = ref.watch(searchQueryProvider).trim().toLowerCase();
  final domain = ref.watch(selectedDomainProvider);
  final category = ref.watch(selectedCategoryProvider);
  final level = ref.watch(selectedLevelProvider);
  final priceMin = ref.watch(projectPriceMinProvider);
  final priceMax = ref.watch(projectPriceMaxProvider);
  final sortOption = ref.watch(projectSortOptionProvider);

  return visible.whenData((projects) {
    var result = projects;

    if (domain != null) {
      result = result.where((p) => p.domain == domain).toList();
    }

    if (category != null) {
      final group = categoryFilterGroups[category] ?? [category];
      result = result.where((p) => group.contains(p.category)).toList();
    }

    if (level != null) {
      result = result.where((p) => p.projectType == level).toList();
    }

    if (query.isNotEmpty) {
      result = result.where((p) {
        return p.title.toLowerCase().contains(query) ||
            p.category.toLowerCase().contains(query) ||
            p.projectType.toLowerCase().contains(query) ||
            p.domain.toLowerCase().contains(query) ||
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

/// Clears every Explore filter except sort (caller may reset sort separately).
void clearExploreFilters(WidgetRef ref) {
  ref.read(searchQueryProvider.notifier).state = '';
  ref.read(selectedDomainProvider.notifier).state = null;
  ref.read(selectedCategoryProvider.notifier).state = null;
  ref.read(selectedLevelProvider.notifier).state = null;
  ref.read(projectPriceMinProvider.notifier).state = null;
  ref.read(projectPriceMaxProvider.notifier).state = null;
}
