// Regression test for the guest Explore grid.
//
// A guest (unauthenticated, `request.auth == null`) must load the public
// published-projects grid. The original bug gated these providers on auth
// state, so a guest got an empty / eternally-loading grid.
//
// These tests consume the providers the way the real grid does — through a
// `ref.watch` in a widget — because the published provider watches the auth
// stream (a StreamProvider watching a StreamProvider). Reading it via
// `.future` from a bare container would hang on that re-subscription; a
// widget settles it naturally. No live Firestore or Firebase is touched: the
// repository is stubbed and the auth-state stream is overridden.

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart'
    as cp;
import 'package:myapp/features/collection/repository/project_repository.dart';

class _FakeAuth extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => null;
}

/// Emits fixed project lists, bypassing `watchPublished()`'s live query and
/// `Project.fromFirestore` (which touches `FirebaseAuth.instance`).
class _StubRepo extends ProjectRepository {
  _StubRepo({
    List<Project> published = const [],
    List<Project> drafts = const [],
  })  : _published = published,
        _drafts = drafts,
        super(firestore: FakeFirebaseFirestore(), auth: _FakeAuth());

  final List<Project> _published;
  final List<Project> _drafts;

  @override
  Stream<List<Project>> watchPublished() =>
      Stream<List<Project>>.value(_published);

  @override
  Stream<List<Project>> watchAllForOwner({required String uid}) =>
      Stream<List<Project>>.value(_drafts);
}

Project _project({
  String id = 'pub-1',
  bool published = true,
  String createdBy = 'owner-1',
}) {
  return Project(
    id: id,
    title: 'Project $id',
    shortDescription: 'A project',
    description: 'More desc',
    category: 'Web Project',
    projectType: 'School Project',
    domain: 'Other',
    price: 100,
    websiteUrl: 'https://example.com',
    features: const [],
    technologies: const [],
    images: const [],
    homeImage: null,
    previewImages: const [],
    demoVideo: null,
    archive: null,
    available: true,
    published: published,
    isOwner: createdBy == 'owner-1',
    createdBy: createdBy,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
    hasExplicitPreviews: false,
  );
}

/// Renders the ids of the visible projects, the way the Explore grid consumes
/// them (via `visibleProjectsProvider`).
class _VisibleIds extends ConsumerWidget {
  const _VisibleIds();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(cp.visibleProjectsProvider);
    return visible.when(
      loading: () => const Text('LOADING'),
      error: (e, _) => Text('ERROR:$e'),
      data: (projects) =>
          Text('IDS:${projects.map((p) => p.id).join(',')}'),
    );
  }
}

Future<void> _pumpWith(
  WidgetTester tester, {
  required List<Override> overrides,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: const MaterialApp(home: Scaffold(body: _VisibleIds())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'guest (signed out) sees published projects — grid is not empty or stuck',
      (tester) async {
    await _pumpWith(tester, overrides: [
      cp.projectRepositoryProvider
          .overrideWith((ref) => _StubRepo(published: [_project(id: 'pub-1')])),
      cp.authStateProvider
          .overrideWith((ref) => Stream<User?>.value(null)), // guest
    ]);

    expect(find.text('LOADING'), findsNothing,
        reason: 'a guest must not be stuck on the loading skeleton');
    expect(find.text('ERROR', findRichText: false), findsNothing,
        reason: 'a guest read of published projects must not error');
    expect(find.textContaining('IDS:'), findsOneWidget,
        reason: 'the visible ids are rendered (data state, not loading/error)');
    expect(find.textContaining('pub-1'), findsOneWidget,
        reason: 'the published project is visible to a guest');
  });

  testWidgets('owner still sees their drafts merged on top of published',
      (tester) async {
    await _pumpWith(tester, overrides: [
      cp.projectRepositoryProvider.overrideWith(
        (ref) => _StubRepo(
          published: [_project(id: 'pub-1')],
          drafts: [_project(id: 'draft-1', published: false)],
        ),
      ),
      cp.authStateProvider.overrideWith(
        (ref) => Stream<User?>.value(_ownerUser('owner-1')),
      ),
    ]);

    expect(find.text('LOADING'), findsNothing);
    expect(find.textContaining('pub-1'), findsOneWidget,
        reason: 'the owner still sees published projects');
    expect(find.textContaining('draft-1'), findsOneWidget,
        reason: 'the owner sees their own draft merged in');
  });
}

User _ownerUser(String uid) => _OwnerUser(uid: uid, email: 'garavindh249@gmail.com');

class _OwnerUser extends Fake implements User {
  _OwnerUser({required String uid, required String email})
      : _uid = uid,
        _email = email;

  final String _uid;
  final String _email;

  @override
  String get uid => _uid;

  @override
  String? get email => _email;
}
