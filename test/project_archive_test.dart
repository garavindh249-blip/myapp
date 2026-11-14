// Tests for ProjectArchive model serialization and validation.
//
// The actual upload to Telegram requires Firebase auth and the Edge Function,
// so it cannot be unit tested here. What IS testable is the model's
// serialization to/from Firestore, which is what the repository depends on.

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';

void main() {
  group('ProjectArchive', () {
    test('toFirestore serializes all fields correctly', () {
      final archive = ProjectArchive(
        fileId: 'telegram_file_id_123',
        fileName: 'index.zip',
        size: 20652359,
        mime: 'application/zip',
      );

      final data = archive.toFirestore();

      expect(data['fileId'], 'telegram_file_id_123');
      expect(data['fileName'], 'index.zip');
      expect(data['size'], 20652359);
      expect(data['mime'], 'application/zip');
    });

    test('fromFirestore deserializes correctly', () {
      final data = {
        'fileId': 'telegram_file_id_456',
        'fileName': 'index.zip',
        'size': 15728640,
        'mime': 'application/zip',
      };

      final archive = ProjectArchive.fromFirestore(data);

      expect(archive.fileId, 'telegram_file_id_456');
      expect(archive.fileName, 'index.zip');
      expect(archive.size, 15728640);
      expect(archive.mime, 'application/zip');
    });

    test('fromFirestore handles missing mime field with default', () {
      final data = {
        'fileId': 'file_789',
        'fileName': 'index.zip',
        'size': 1024,
      };

      final archive = ProjectArchive.fromFirestore(data);

      expect(
        archive.mime,
        'application/zip',
        reason: 'mime should default to application/zip when missing',
      );
    });

    test('isValid returns true for complete archive', () {
      final archive = ProjectArchive(
        fileId: 'valid_file_id',
        fileName: 'index.zip',
        size: 1000,
        mime: 'application/zip',
      );

      expect(archive.isValid, isTrue);
    });

    test('isValid returns false for empty fileId', () {
      final archive = ProjectArchive(
        fileId: '',
        fileName: 'index.zip',
        size: 1000,
        mime: 'application/zip',
      );

      expect(archive.isValid, isFalse);
    });

    test('isValid returns false for empty fileName', () {
      final archive = ProjectArchive(
        fileId: 'file_123',
        fileName: '',
        size: 1000,
        mime: 'application/zip',
      );

      expect(archive.isValid, isFalse);
    });

    test('isValid returns false for zero size', () {
      final archive = ProjectArchive(
        fileId: 'file_123',
        fileName: 'index.zip',
        size: 0,
        mime: 'application/zip',
      );

      expect(archive.isValid, isFalse);
    });

    test('isValid returns false for negative size', () {
      final archive = ProjectArchive(
        fileId: 'file_123',
        fileName: 'index.zip',
        size: -1,
        mime: 'application/zip',
      );

      expect(archive.isValid, isFalse);
    });

    test('roundtrip through Firestore preserves all data', () {
      final original = ProjectArchive(
        fileId: 'roundtrip_file_id',
        fileName: 'index.zip',
        size: 5242880,
        mime: 'application/zip',
      );

      final data = original.toFirestore();
      final restored = ProjectArchive.fromFirestore(data);

      expect(restored.fileId, original.fileId);
      expect(restored.fileName, original.fileName);
      expect(restored.size, original.size);
      expect(restored.mime, original.mime);
    });

    test('size can be 50 MB (Telegram limit)', () {
      final archive = ProjectArchive(
        fileId: 'large_file',
        fileName: 'index.zip',
        size: 52428800, // exactly 50 MB
        mime: 'application/zip',
      );

      expect(archive.isValid, isTrue);
      expect(archive.size, 52428800);
    });

    test('serialization handles numeric size types from Firestore', () {
      // Firestore might return size as int or double depending on the client
      final dataWithInt = {
        'fileId': 'file_int',
        'fileName': 'index.zip',
        'size': 1024,
      };

      final dataWithDouble = {
        'fileId': 'file_double',
        'fileName': 'index.zip',
        'size': 1024.0,
      };

      final archiveFromInt = ProjectArchive.fromFirestore(dataWithInt);
      final archiveFromDouble = ProjectArchive.fromFirestore(dataWithDouble);

      expect(archiveFromInt.size, 1024);
      expect(archiveFromDouble.size, 1024);
    });
  });

  group('Project with archive', () {
    test('toFirestore includes archive when present', () {
      final archive = ProjectArchive(
        fileId: 'archive_file_id',
        fileName: 'index.zip',
        size: 1048576,
        mime: 'application/zip',
      );

      final project = Project(
        id: 'p1',
        title: 'Test Project',
        shortDescription: 'Short desc',
        description: 'Full description',
        category: 'Web App (Dart)',
        projectType: 'Mini Project',
        price: 100,
        websiteUrl: 'https://example.com',
        features: const [],
        technologies: const [],
        images: const [],
        archive: archive,
        demoVideo: null,
        available: true,
        published: true,
        isOwner: true,
        createdBy: 'owner',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final data = project.toFirestore();

      expect(data.containsKey('archive'), isTrue);
      expect(data['archive'], isA<Map>());
      final archiveData = data['archive'] as Map<String, dynamic>;
      expect(archiveData['fileId'], 'archive_file_id');
      expect(archiveData['fileName'], 'index.zip');
      expect(archiveData['size'], 1048576);
    });

    test('toFirestore omits archive when null', () {
      final project = Project(
        id: 'p2',
        title: 'Test Project',
        shortDescription: 'Short desc',
        description: 'Full description',
        category: 'Web App (Dart)',
        projectType: 'Mini Project',
        price: 100,
        websiteUrl: 'https://example.com',
        features: const [],
        technologies: const [],
        images: const [],
        archive: null, // No archive
        demoVideo: null,
        available: true,
        published: true,
        isOwner: true,
        createdBy: 'owner',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final data = project.toFirestore();

      expect(
        data.containsKey('archive'),
        isFalse,
        reason: 'Null archive should not be written to Firestore',
      );
    });

    test('legacy project without archive field can be saved', () {
      // Simulates a project created before the archive feature
      final project = Project(
        id: 'legacy',
        title: 'Legacy Project',
        shortDescription: 'Short',
        description: 'Desc',
        category: 'Web App (Dart)',
        projectType: 'Mini Project',
        price: 50,
        websiteUrl: 'https://example.com',
        features: const [],
        technologies: const [],
        images: const [],
        // archive field absent (null)
        demoVideo: null,
        available: true,
        published: true,
        isOwner: true,
        createdBy: 'owner',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final data = project.toFirestore();

      // Should not crash and should not include archive key
      expect(data.containsKey('archive'), isFalse);
      expect(data['title'], 'Legacy Project');
    });
  });
}
