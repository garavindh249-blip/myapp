import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';

Map<String, dynamic> _baseDoc({
  String runGuideWindows = '',
  String runGuideLinux = '',
}) {
  return {
    'title': 'Test Project',
    'shortDescription': 'A short desc',
    'description': 'A full description here',
    'category': 'Web Project',
    'projectType': 'School Project',
    'price': 0,
    'websiteUrl': 'https://example.com',
    'features': <dynamic>[],
    'technologies': <dynamic>[],
    'images': <dynamic>[],
    'available': true,
    'published': false,
    'createdBy': 'uid-owner',
    'createdAt': Timestamp.fromDate(DateTime(2023, 11, 14)),
    'updatedAt': Timestamp.fromDate(DateTime(2023, 11, 14, 0, 0, 1)),
    if (runGuideWindows.isNotEmpty) 'runGuideWindows': runGuideWindows,
    if (runGuideLinux.isNotEmpty) 'runGuideLinux': runGuideLinux,
  };
}

void main() {
  group('Project run-guide fields', () {
    test('fromMap gives empty strings when guide fields are absent', () {
      final proj = Project.fromMap(_baseDoc());
      expect(proj.runGuideWindows, '');
      expect(proj.runGuideLinux, '');
    });

    test('fromMap reads guide fields when present', () {
      final proj = Project.fromMap(
        _baseDoc(
          runGuideWindows: 'Win steps',
          runGuideLinux: 'Linux steps',
        ),
      );
      expect(proj.runGuideWindows, 'Win steps');
      expect(proj.runGuideLinux, 'Linux steps');
    });

    test('toFirestore omits empty guide fields', () {
      final now = DateTime.now();
      final proj = Project(
        id: 'x',
        title: 'T',
        shortDescription: 's',
        description: 'd',
        category: 'Web Project',
        projectType: 'School Project',
        price: 0,
        websiteUrl: 'https://x.com',
        features: const [],
        technologies: const [],
        images: const [],
        demoVideo: null,
        available: true,
        published: false,
        isOwner: true,
        createdBy: 'uid',
        createdAt: now,
        updatedAt: now,
      );
      final map = proj.toFirestore();
      expect(map.containsKey('runGuideWindows'), isFalse);
      expect(map.containsKey('runGuideLinux'), isFalse);
    });

    test('toFirestore includes non-empty guide fields', () {
      final now = DateTime.now();
      final proj = Project(
        id: 'x',
        title: 'T',
        shortDescription: 's',
        description: 'd',
        category: 'Web Project',
        projectType: 'School Project',
        price: 0,
        websiteUrl: 'https://x.com',
        features: const [],
        technologies: const [],
        images: const [],
        demoVideo: null,
        available: true,
        published: false,
        isOwner: true,
        createdBy: 'uid',
        createdAt: now,
        updatedAt: now,
        runGuideWindows: 'Step 1 – Hello',
        runGuideLinux: 'Step 1 – Hi',
      );
      final map = proj.toFirestore();
      expect(map['runGuideWindows'], 'Step 1 – Hello');
      expect(map['runGuideLinux'], 'Step 1 – Hi');
    });

    test('trimming is applied: whitespace-only becomes empty', () {
      final now = DateTime.now();
      final proj = Project(
        id: 'x',
        title: 'T',
        shortDescription: 's',
        description: 'd',
        category: 'Web Project',
        projectType: 'School Project',
        price: 0,
        websiteUrl: 'https://x.com',
        features: const [],
        technologies: const [],
        images: const [],
        demoVideo: null,
        available: true,
        published: false,
        isOwner: true,
        createdBy: 'uid',
        createdAt: now,
        updatedAt: now,
        runGuideWindows: '   ',
        runGuideLinux: 'Step 1 - test',
      );
      final map = proj.toFirestore();
      expect(map.containsKey('runGuideWindows'), isFalse);
      expect(map['runGuideLinux'], 'Step 1 - test');
    });
  });
}
