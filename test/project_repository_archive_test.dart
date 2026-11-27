// Unit tests for ProjectRepository archive clearing (F3) and preservation.

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/repository/project_repository.dart';

class FakeUser extends Fake implements User {
  @override
  Future<String> getIdToken([bool forceRefresh = false]) async => 'fake-token';
}

class FakeFirebaseAuth extends Fake implements FirebaseAuth {
  final User? _user;
  FakeFirebaseAuth(this._user);

  @override
  User? get currentUser => _user;
}

void main() {
  group('ProjectRepository Archive Tests (F3)', () {
    late FakeFirebaseFirestore fakeFirestore;
    late ProjectRepository repo;
    late FakeUser fakeUser;

    setUp(() {
      fakeFirestore = FakeFirebaseFirestore();
      fakeUser = FakeUser();
      repo = ProjectRepository(
        firestore: fakeFirestore,
        auth: FakeFirebaseAuth(fakeUser),
      );
    });

    Project createTestProject({String id = 'proj-1', ProjectArchive? archive}) {
      return Project(
        id: id,
        title: 'Test Project',
        shortDescription: 'Short',
        description: 'Description',
        category: 'Web Project',
        projectType: 'Template',
        price: 0,
        websiteUrl: 'https://example.com',
        features: const ['Login'],
        technologies: const ['Flutter'],
        images: const [],
        archive: archive,
        demoVideo: null,
        available: true,
        published: true,
        isOwner: true,
        createdBy: 'owner-1',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
    }

    test('archive removal clears archive field in Firestore', () async {
      // 1. Seed project with an archive
      final initialArchive = ProjectArchive(
        fileId: 'file-123',
        fileName: 'index.zip',
        size: 1000,
      );
      final initialProject = createTestProject(archive: initialArchive);

      await fakeFirestore.collection('projects').doc('proj-1').set(initialProject.toFirestore());

      // Verify archive exists in seeded doc
      var docSnap = await fakeFirestore.collection('projects').doc('proj-1').get();
      expect(docSnap.data()?['archive'], isNotNull);

      // 2. Update project with archive removed (archive: null)
      final updatedProject = createTestProject(archive: null);
      await repo.updateProject(updatedProject);

      // 3. Verify archive field is removed from Firestore
      docSnap = await fakeFirestore.collection('projects').doc('proj-1').get();
      expect(docSnap.data()?.containsKey('archive'), isFalse);
    });

    test('archive preservation keeps archive untouched when modified without archive change', () async {
      // 1. Seed project with an archive
      final initialArchive = ProjectArchive(
        fileId: 'file-456',
        fileName: 'index.zip',
        size: 2000,
      );
      final initialProject = createTestProject(archive: initialArchive);

      await fakeFirestore.collection('projects').doc('proj-1').set(initialProject.toFirestore());

      // 2. Update project with same archive (untouched) but changed title
      final updatedProject = Project(
        id: 'proj-1',
        title: 'Updated Title',
        shortDescription: 'Short',
        description: 'Description',
        category: 'Web Project',
        projectType: 'Template',
        price: 0,
        websiteUrl: 'https://example.com',
        features: const ['Login'],
        technologies: const ['Flutter'],
        images: const [],
        archive: initialArchive,
        demoVideo: null,
        available: true,
        published: true,
        isOwner: true,
        createdBy: 'owner-1',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await repo.updateProject(updatedProject);

      // 3. Verify archive is preserved in Firestore
      final docSnap = await fakeFirestore.collection('projects').doc('proj-1').get();
      expect(docSnap.data()?['archive'], isNotNull);
      expect(docSnap.data()?['archive']['fileId'], 'file-456');
      expect(docSnap.data()?['title'], 'Updated Title');
    });
  });
}
