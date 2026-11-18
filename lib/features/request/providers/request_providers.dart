import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../constants/request_status.dart';
import '../data/request_repository.dart';
import '../models/project_request.dart';
import '../../collection/providers/collection_providers.dart';

final requestRepositoryProvider = Provider<RequestRepository>((ref) {
  return RequestRepository(
    firestore: FirebaseFirestore.instance,
    auth: FirebaseAuth.instance,
  );
});

final createRequestProvider = FutureProvider.autoDispose
    .family<ProjectRequest, CreateRequestParams>((ref, params) async {
      final repo = ref.read(requestRepositoryProvider);
      return repo.createRequest(
        title: params.title,
        description: params.description,
        finalSubmissionDate: params.finalSubmissionDate,
      );
    });

class CreateRequestParams {
  final String title;
  final String description;
  final DateTime finalSubmissionDate;

  CreateRequestParams({
    required this.title,
    required this.description,
    required this.finalSubmissionDate,
  });
}

final myRequestsStreamProvider = StreamProvider<List<ProjectRequest>>((ref) {
  final repo = ref.read(requestRepositoryProvider);
  return repo.watchMyRequests();
});

// ---------------------------------------------------------------------
// OWNER ONLY
// ---------------------------------------------------------------------

/// Every request, newest first. ONE live subscription shared by the inbox and
/// the bottom-nav badge, so the count never costs an extra read.
final ownerRequestsProvider = StreamProvider<List<ProjectRequest>>((ref) {
  if (!ref.watch(ownerStatusProvider)) return Stream.value([]);
  return ref.read(requestRepositoryProvider).watchAllRequests();
});

/// How many requests the owner has not opened yet.
final unseenRequestCountProvider = Provider<int>((ref) {
  final requests = ref.watch(ownerRequestsProvider).valueOrNull;
  if (requests == null) return 0;
  return requests.where((r) => r.isUnseen).length;
});

/// Active filter chip. null means "All".
final requestFilterProvider = StateProvider<String?>((ref) => null);

/// Search box contents, matched against name, college, title and description.
final requestSearchProvider = StateProvider<String>((ref) => '');

/// false = newest first, true = nearest deadline first.
final requestSortByDeadlineProvider = StateProvider<bool>((ref) => false);

/// Hide junk requests (needs review) toggle.
final hideJunkProvider = StateProvider<bool>((ref) => false);

/// The list the inbox actually renders: filtered, searched and sorted
/// client-side so no composite Firestore index is ever needed.
final visibleOwnerRequestsProvider = Provider<List<ProjectRequest>>((ref) {
  final requests = ref.watch(ownerRequestsProvider).valueOrNull;
  if (requests == null) return [];

  final filter = ref.watch(requestFilterProvider);
  final query = ref.watch(requestSearchProvider).trim().toLowerCase();
  final byDeadline = ref.watch(requestSortByDeadlineProvider);
  final hideJunk = ref.watch(hideJunkProvider);

  var result = requests;

  if (filter == 'Needs review') {
    result = result.where((r) => RequestQuality.isNeedsReview(r)).toList();
  } else {
    if (filter != null) {
      result = result.where((r) => r.status == filter).toList();
    }
    if (hideJunk) {
      result = result.where((r) => !RequestQuality.isNeedsReview(r)).toList();
    }
  }

  if (query.isNotEmpty) {
    result = result.where((r) {
      return r.studentName.toLowerCase().contains(query) ||
          r.college.toLowerCase().contains(query) ||
          r.title.toLowerCase().contains(query) ||
          r.description.toLowerCase().contains(query);
    }).toList();
  }

  final sorted = [...result];
  if (byDeadline) {
    sorted.sort((a, b) {
      final aDone = a.status == 'Delivered' || a.status == 'Cancelled';
      final bDone = b.status == 'Delivered' || b.status == 'Cancelled';
      if (aDone != bDone) return aDone ? 1 : -1;
      return a.finalSubmissionDate.compareTo(b.finalSubmissionDate);
    });
  } else {
    sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }
  return sorted;
});

/// Request count per status, computed from the UNFILTERED list so switching
/// chips never shows a misleading zero.
final requestStatusCountsProvider = Provider<Map<String, int>>((ref) {
  final requests = ref.watch(ownerRequestsProvider).valueOrNull;
  final counts = <String, int>{};
  if (requests == null) return counts;
  for (final r in requests) {
    counts[r.status] = (counts[r.status] ?? 0) + 1;
  }
  counts['Needs review'] = requests.where((r) => RequestQuality.isNeedsReview(r)).length;
  return counts;
});
