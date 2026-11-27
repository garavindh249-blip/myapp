import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/project.dart';

final firestoreProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

final authProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  return ProjectRepository(
    firestore: ref.read(firestoreProvider),
    auth: ref.read(authProvider),
  );
});

class ProjectRepository {
  final FirebaseFirestore firestore;
  final FirebaseAuth auth;

  ProjectRepository({required this.firestore, required this.auth});

  CollectionReference<Map<String, dynamic>> get _projects =>
      firestore.collection('projects');

  CollectionReference<Map<String, dynamic>> _saved(String uid) =>
      firestore.collection('users').doc(uid).collection('saved');

  // No orderBy here: a composite index would be required for
  // where('published') + orderBy(createdAt). Sorting happens client-side.
  Stream<List<Project>> watchPublished() {
    return _projects
        .where('published', isEqualTo: true)
        .snapshots()
        .map((snapshot) => _sortedByCreatedAt(snapshot.docs));
  }

  /// Drafts + published projects created by this user. Used for the owner's
  /// own view so "Draft" cards appear only for the owner.
  Stream<List<Project>> watchAllForOwner({required String uid}) {
    return _projects
        .where('createdBy', isEqualTo: uid)
        .snapshots()
        .map((snapshot) => _sortedByCreatedAt(snapshot.docs));
  }

  List<Project> _sortedByCreatedAt(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    // Defensive: `Project.fromFirestore` uses hard casts, so ONE malformed
    // document used to throw inside `map` and terminate the whole stream,
    // turning the grid into "Could not load projects". A single bad row must
    // not be able to hide every other project, so it is skipped and logged.
    final projects = <Project>[];
    for (final doc in docs) {
      try {
        projects.add(Project.fromFirestore(doc));
      } on Object catch (error) {
        assert(() {
          // ignore: avoid_print
          print('Skipping unreadable project ${doc.id}: $error');
          return true;
        }());
      }
    }
    projects.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return projects;
  }

  Stream<Project?> watchProject(String projectId) {
    return _projects.doc(projectId).snapshots().map((snap) {
      if (!snap.exists) return null;
      return Project.fromFirestore(snap);
    });
  }

  /// Forces a token refresh so Firestore calls carry a fresh credential.
  Future<void> _requireSignedIn() async {
    final user = auth.currentUser;
    if (user == null) throw Exception('You must be signed in.');
    await user.getIdToken();
  }

  Future<Project> createProject(Project project) async {
    await _requireSignedIn();
    await _projects.add(project.toFirestore());
    return project;
  }

  Future<Project> updateProject(Project project) async {
    await _requireSignedIn();
    final docRef = _projects.doc(project.id);
    final data = project.toFirestore();
    if (project.archive == null) {
      final docSnap = await docRef.get();
      if (docSnap.exists) {
        final existingData = docSnap.data();
        if (existingData != null && existingData.containsKey('archive')) {
          data['archive'] = FieldValue.delete();
        }
      }
    }
    await docRef.update(data);
    return project;
  }

  Future<void> deleteProject(String projectId) async {
    await _requireSignedIn();
    await _projects.doc(projectId).delete();
  }

  /// Publish / unpublish toggle from the owner card menu.
  Future<void> setPublished(String projectId, bool published) async {
    await _requireSignedIn();
    await _projects.doc(projectId).update({
      'published': published,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Persists the saved/unsaved state in users/{uid}/saved/{projectId}.
  Future<void> setSaved(String projectId, bool saved) async {
    final user = auth.currentUser;
    if (user == null) return;
    await _requireSignedIn();
    final doc = _saved(user.uid).doc(projectId);
    if (saved) {
      await doc.set({'projectId': projectId});
    } else {
      await doc.delete();
    }
  }

  Stream<bool> watchSaved(String projectId) {
    final user = auth.currentUser;
    if (user == null) return Stream.value(false);
    return _saved(
      user.uid,
    ).doc(projectId).snapshots().map((snap) => snap.exists);
  }

  Stream<Set<String>> watchSavedIds() {
    final user = auth.currentUser;
    if (user == null) return Stream.value(<String>{});
    return _saved(
      user.uid,
    ).snapshots().map((snap) => snap.docs.map((d) => d.id).toSet());
  }
}
