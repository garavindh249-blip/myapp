import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/constants/project_constants.dart';

Map<String, dynamic> _baseDoc({String? domain}) {
  return {
    'title': 'Test Project',
    'shortDescription': 'A short desc',
    'description': 'A full description here',
    'category': 'Web Project',
    'projectType': 'School Project',
    'domain': domain,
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
  };
}

void main() {
  group('Project domain field', () {
    test('fromMap returns defaultProjectDomain when key is absent', () {
      final doc = _baseDoc(domain: null);
      doc.remove('domain');
      final proj = Project.fromMap(doc);
      expect(proj.domain, defaultProjectDomain);
    });

    test('fromMap returns defaultProjectDomain when key is missing from map', () {
      final doc = <String, dynamic>{
        'title': 'T',
        'shortDescription': 's',
        'description': 'd',
        'category': 'Web Project',
        'projectType': 'School Project',
        'price': 0,
        'websiteUrl': 'https://x.com',
        'features': <dynamic>[],
        'technologies': <dynamic>[],
        'images': <dynamic>[],
        'available': true,
        'published': false,
        'createdBy': 'uid',
        'createdAt': Timestamp.fromDate(DateTime.now()),
        'updatedAt': Timestamp.fromDate(DateTime.now()),
      };
      final proj = Project.fromMap(doc);
      expect(proj.domain, defaultProjectDomain);
    });

    test('fromMap reads a valid domain string', () {
      final proj = Project.fromMap(_baseDoc(domain: 'E-commerce'));
      expect(proj.domain, 'E-commerce');
    });

    test('fromMap falls back to default for a blank domain', () {
      final proj = Project.fromMap(_baseDoc(domain: ''));
      expect(proj.domain, defaultProjectDomain);
    });

    test('fromMap falls back to default for whitespace-only domain', () {
      final proj = Project.fromMap(_baseDoc(domain: '   '));
      expect(proj.domain, defaultProjectDomain);
    });

    test('fromMap does not hard-cast non-string domain values', () {
      final doc = _baseDoc();
      doc['domain'] = 123;
      final proj = Project.fromMap(doc);
      expect(proj.domain, defaultProjectDomain);
    });

    test('toFirestore writes domain as-is (no trimming)', () {
      final now = DateTime.now();
      final proj = Project(
        id: 'x',
        title: 'T',
        shortDescription: 's',
        description: 'd',
        category: 'Web Project',
        projectType: 'School Project',
        domain: 'Finance & Tracker',
        price: 100,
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
      expect(map['domain'], 'Finance & Tracker');
    });

    test('defaultProjectDomain constant exists and is Other', () {
      expect(defaultProjectDomain, 'Other');
    });

    test('projectDomains contains at least the required entries', () {
      expect(projectDomains.contains('E-commerce'), isTrue);
      expect(projectDomains.contains('Portfolio'), isTrue);
      expect(projectDomains.contains('Education & Campus'), isTrue);
      expect(projectDomains.contains('Healthcare'), isTrue);
      expect(projectDomains.contains('Finance & Tracker'), isTrue);
      expect(projectDomains.contains('Food & Delivery'), isTrue);
      expect(projectDomains.contains('Social & Chat'), isTrue);
      expect(projectDomains.contains('Management System'), isTrue);
      expect(projectDomains.contains('Other'), isTrue);
    });
  });
}
