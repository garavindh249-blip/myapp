import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../collection/models/project.dart';
import '../../collection/providers/collection_providers.dart';
import '../data/purchases_repository.dart';
import '../models/purchase.dart';

/// A verified purchase joined with the project document it points at.
///
/// [project] is null when the project was deleted, is no longer readable, or
/// was unpublished. That is NOT an error: the student still owns what they paid
/// for. The card falls back to the title stored on the purchase, and the
/// download still works because the archive comes from the purchase record.
class PurchasedProject {
  final Purchase purchase;
  final Project? project;

  PurchasedProject({required this.purchase, this.project});

  /// The project's live title when it still exists, else the title recorded at
  /// purchase time.
  String get title {
    final live = project?.title;
    if (live != null && live.isNotEmpty) return live;
    if (purchase.projectTitle.isNotEmpty) return purchase.projectTitle;
    return 'Purchased project';
  }

  /// Whether the project can still be opened on its detail screen.
  bool get canViewProject => project != null;
}

final purchasesRepositoryProvider = Provider<PurchasesRepository>(
  (ref) => PurchasesRepository(ref.watch(firestoreProvider)),
);

/// The signed-in student's completed purchases, newest first.
///
/// DELIBERATELY SCOPED TO THE AUTHENTICATED UID. There is no parameterised
/// variant, so no screen can ask for another student's purchases: the uid comes
/// from the Firebase auth stream, and the Firestore rule independently refuses
/// any query that is not filtered to exactly that uid.
///
/// Watches [authStateProvider] so signing out empties the list instead of
/// leaving the previous student's purchases on screen.
///
/// Project metadata costs one `get()` per purchase (N+1). That is bounded by
/// how many projects a student has actually paid for, and it avoids a
/// cross-collection join Firestore cannot express anyway. A failed lookup for
/// one project never fails the whole list — the purchase is kept without its
/// metadata (see [PurchasedProject]).
final myPurchasesProvider = FutureProvider.autoDispose<List<PurchasedProject>>((
  ref,
) async {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid ?? '';
  if (uid.isEmpty) return const <PurchasedProject>[];

  final purchases = await ref
      .watch(purchasesRepositoryProvider)
      .fetchVerifiedForStudent(uid);
  if (purchases.isEmpty) return const <PurchasedProject>[];

  final firestore = ref.watch(firestoreProvider);
  final isOwner = ref.watch(ownerStatusProvider);

  return Future.wait(
    purchases.map((purchase) async {
      Project? project;
      try {
        final doc = await firestore
            .collection('projects')
            .doc(purchase.projectId)
            .get();
        if (doc.exists) {
          final parsed = Project.fromFirestore(doc);
          // Students only ever see published projects; the owner may also see
          // their own drafts, matching Collection and Saved Projects.
          if (isOwner || parsed.published) project = parsed;
        }
      } on Object {
        // Deleted, unpublished or unreadable: keep the purchase, drop the
        // metadata. Never let one bad project fail the purchase list.
      }
      return PurchasedProject(purchase: purchase, project: project);
    }),
  );
});
