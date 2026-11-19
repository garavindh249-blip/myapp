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
final onlyAvailableProvider = StateProvider<bool>((ref) => false);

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

/// Price bucket provider: generates data-driven price buckets from visible projects.
/// Returns list of (label, min, max) where label includes count when > 0.
final priceBucketsProvider = Provider<List<(String, double, double)>>((ref) {
  final visible = ref.watch(visibleProjectsProvider).valueOrNull ?? [];
  if (visible.isEmpty) return const [];

  final prices = visible.map((p) => p.price.toDouble()).toList()
    ..sort();
  final minPrice = prices.first;
  final maxPrice = prices.last;

  // Round bounds to nearest ₹50
  int roundTo50(double v) => (v / 50).round() * 50;
  final roundedMin = roundTo50(minPrice);
  final roundedMax = roundTo50(maxPrice);

  if (roundedMin == roundedMax) return const [];

  // Create up to 3 buckets
  final bucketSize = ((roundedMax - roundedMin) / 3).ceil().toDouble();
  final buckets = <(String, double, double)>[];

  // Bucket 1: Under first threshold
  final t1 = roundedMin + bucketSize;
  buckets.add(('Under ₹${t1.round()}', roundedMin.toDouble(), t1));

  // Bucket 2: Middle range (if different enough)
  if (bucketSize * 2 < roundedMax - roundedMin) {
    final t2 = roundedMin + bucketSize * 2;
    buckets.add(('₹${t1.round()} - ₹${t2.round()}', t1, t2));
  }

  // Bucket 3: And above
  buckets.add(('₹${roundedMax.round()} & above', roundedMax.toDouble(), double.infinity));

  // Count projects in each bucket and filter empty ones
  return buckets.where((bucket) {
    final count = visible.where((p) {
      final price = p.price.toDouble();
      return price >= bucket.$2 && (bucket.$3 == double.infinity ? true : price < bucket.$3);
    }).length;
    return count > 0;
  }).map((bucket) {
    final count = visible.where((p) {
      final price = p.price.toDouble();
      return price >= bucket.$2 && (bucket.$3 == double.infinity ? true : price < bucket.$3);
    }).length;
    final prefix = bucket.$1;
    return ('$prefix ($count)', bucket.$2, bucket.$3);
  }).toList();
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
  final priceRange = ref.watch(projectPriceRangeProvider);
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

    if (priceRange != null) {
      result = result.where((p) => p.price >= priceRange.start && p.price <= priceRange.end).toList();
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
