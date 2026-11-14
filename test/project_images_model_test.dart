// Tests for the separate cover / preview image model.
//
// All of these run WITHOUT Firebase: `Project.fromMap` exists precisely so a
// document can be exercised without a live Firestore, which is the same
// constraint documented in account_deletion_test.dart.
//
// Timestamps are real Firestore `Timestamp`s because the model reads them as
// such; nothing here touches the network or FirebaseAuth.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/models/project_image.dart';

Map<String, dynamic> imageMap(
  String id, {
  String thumb = '',
  String name = '',
  int size = 1,
}) {
  return {
    'fileId': id,
    'thumbFileId': thumb.isEmpty ? '${id}_t' : thumb,
    'fileName': name.isEmpty ? '$id.jpg' : name,
    'size': size,
  };
}

Map<String, dynamic> doc({
  List<dynamic>? images,
  Object? homeImage,
  bool includePreviews = false,
  Object? previewImages,
}) {
  return {
    'title': 'Solar Panel System',
    'shortDescription': 'A short description',
    'description': 'A longer description',
    'category': 'Web App (Dart)',
    'projectType': 'Mini Project',
    'price': 999,
    'websiteUrl': 'https://example.com',
    'features': <String>['one', 'two'],
    'technologies': <String>['Dart', 'Flutter'],
    'images': images ?? <dynamic>[],
    'homeImage': ?homeImage,
    if (includePreviews) 'previewImages': previewImages ?? <dynamic>[],
    'available': true,
    'published': true,
    'createdBy': 'owner-uid',
    'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
    'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 2)),
  };
}

void main() {
  group('legacy documents (images only)', () {
    test('the first image is the cover', () {
      final project = Project.fromMap(
        doc(images: [imageMap('a'), imageMap('b')]),
      );

      expect(project.homeImage, isNull, reason: 'no explicit field exists');
      expect(project.coverImage!.fileId, 'a');
    });

    test('the remaining images become the preview gallery', () {
      final project = Project.fromMap(
        doc(images: [imageMap('a'), imageMap('b'), imageMap('c')]),
      );

      expect(project.galleryImages.map((i) => i.fileId).toList(), ['b', 'c']);
    });

    test('a single legacy image is the cover and leaves no previews', () {
      final project = Project.fromMap(doc(images: [imageMap('a')]));

      expect(project.coverImage!.fileId, 'a');
      expect(project.galleryImages, isEmpty);
    });

    test('a legacy project with no images at all does not crash', () {
      final project = Project.fromMap(doc());

      expect(project.coverImage, isNull);
      expect(project.galleryImages, isEmpty);
    });

    test('unusable legacy images are skipped rather than rendered', () {
      // An entry with no fileId cannot be fetched, so it must not become the
      // cover nor a gallery item.
      final project = Project.fromMap(
        doc(
          images: [
            <String, dynamic>{'thumbFileId': 'orphan_t'},
            imageMap('b'),
          ],
        ),
      );

      expect(project.coverImage!.fileId, 'b');
      expect(project.galleryImages, isEmpty);
    });
  });

  group('explicit homeImage / previewImages', () {
    test('the explicit cover wins over the legacy first image', () {
      final project = Project.fromMap(
        doc(
          images: [imageMap('legacy')],
          homeImage: imageMap('cover'),
          includePreviews: true,
          previewImages: [imageMap('p1'), imageMap('p2')],
        ),
      );

      expect(project.coverImage!.fileId, 'cover');
      expect(project.galleryImages.map((i) => i.fileId).toList(), ['p1', 'p2']);
    });

    test('the cover is NOT mixed into the preview gallery', () {
      final project = Project.fromMap(
        doc(
          homeImage: imageMap('cover'),
          includePreviews: true,
          previewImages: [imageMap('p1')],
        ),
      );

      expect(
        project.galleryImages.map((i) => i.fileId),
        isNot(contains('cover')),
      );
    });

    test('an explicitly EMPTY preview list stays empty', () {
      // The owner deliberately cleared the gallery; it must not be refilled
      // from the legacy images.
      final project = Project.fromMap(
        doc(
          images: [imageMap('a'), imageMap('b'), imageMap('c')],
          homeImage: imageMap('cover'),
          includePreviews: true,
          previewImages: <dynamic>[],
        ),
      );

      expect(project.previewImages, isEmpty);
      expect(project.galleryImages, isEmpty);
    });

    test('an empty previewImages key with legacy images still hides them', () {
      final project = Project.fromMap(
        doc(images: [imageMap('a'), imageMap('b')], includePreviews: true),
      );

      expect(project.galleryImages, isEmpty);
    });

    test('a null previewImages value is treated as empty, not legacy', () {
      final project = Project.fromMap(
        doc(
          images: [imageMap('a'), imageMap('b')],
          includePreviews: true,
          previewImages: null,
        ),
      );

      expect(project.galleryImages, isEmpty);
    });
  });

  group('malformed data never throws', () {
    test('a missing homeImage key', () {
      expect(() => Project.fromMap(doc()), returnsNormally);
    });

    test('homeImage that is not a Map', () {
      final project = Project.fromMap(doc(homeImage: 'not-a-map'));
      expect(project.homeImage, isNull);
      expect(project.coverImage, isNull);
    });

    test('homeImage with no fileId is ignored', () {
      final project = Project.fromMap(
        doc(homeImage: <String, dynamic>{'thumbFileId': 'x'}),
      );
      expect(project.homeImage, isNull);
    });

    test('previewImages that is not a List', () {
      final project = Project.fromMap(
        doc(includePreviews: true, previewImages: 'nope'),
      );
      expect(project.galleryImages, isEmpty);
    });

    test('previewImages containing non-Map entries', () {
      final project = Project.fromMap(
        doc(
          includePreviews: true,
          previewImages: [imageMap('good'), 'junk', 42, null],
        ),
      );
      expect(project.galleryImages.map((i) => i.fileId), ['good']);
    });

    test('previewImages containing maps with wrong field types', () {
      final project = Project.fromMap(
        doc(
          includePreviews: true,
          previewImages: [
            <String, dynamic>{
              'fileId': 'ok',
              'thumbFileId': 'ok_t',
              'fileName': 'ok.jpg',
              'size': 'not-a-number',
            },
          ],
        ),
      );
      // The bad `size` degrades to 0 and the entry survives.
      expect(project.galleryImages.single.size, 0);
      expect(project.galleryImages.single.fileId, 'ok');
    });

    test('an image map missing thumbFileId parses instead of throwing', () {
      final image = ProjectImage.fromFirestore(<String, dynamic>{
        'fileId': 'only-id',
      });

      expect(image.fileId, 'only-id');
      expect(image.thumbFileId, '');
      expect(image.size, 0);
    });

    test('an entirely empty image map is not "usable"', () {
      final image = ProjectImage.fromFirestore(const {});
      expect(image.isUsable, isFalse);
    });

    test('images that is not a List', () {
      final project = Project.fromMap(<String, dynamic>{
        ...doc(),
        'images': 'broken',
      });
      expect(project.images, isEmpty);
      expect(project.coverImage, isNull);
    });
  });

  group('toFirestore', () {
    test(
      'keeps the legacy images field for rollback and existing consumers',
      () {
        final project = Project.fromMap(
          doc(
            images: [imageMap('a')],
            homeImage: imageMap('a'),
            includePreviews: true,
            previewImages: [imageMap('b')],
          ),
        );

        final out = project.toFirestore();

        // The model is a faithful serializer: it writes exactly the `images` it
        // was given, so an old client reading the document is unaffected. The
        // cover-first invariant is the upload screen's job (covered by the
        // "legacy document re-saved" case below).
        expect((out['images'] as List).length, 1);
        expect((out['images'] as List).first['fileId'], 'a');
      },
    );

    test('serialises the new fields', () {
      final project = Project.fromMap(
        doc(
          homeImage: imageMap('cover'),
          includePreviews: true,
          previewImages: [imageMap('p1')],
        ),
      );

      final out = project.toFirestore();

      expect((out['homeImage'] as Map)['fileId'], 'cover');
      expect((out['previewImages'] as List).length, 1);
    });

    test('omits homeImage rather than writing an explicit null', () {
      final project = Project.fromMap(doc(images: [imageMap('a')]));
      final out = project.toFirestore();

      expect(out.containsKey('homeImage'), isFalse);
    });

    test('always writes previewImages, even when empty', () {
      // The KEY is what marks the document as having an intentional, empty
      // gallery, so it must survive a round trip.
      final project = Project.fromMap(
        doc(images: [imageMap('a'), imageMap('b')], includePreviews: true),
      );

      expect(project.toFirestore()['previewImages'], isEmpty);
    });

    test('round-trips cover and previews through a save/load cycle', () {
      final original = Project.fromMap(
        doc(
          homeImage: imageMap('cover'),
          includePreviews: true,
          previewImages: [imageMap('p1'), imageMap('p2')],
        ),
      );

      // Re-read the exact map that would be written to Firestore.
      final reloaded = Project.fromMap(original.toFirestore());

      expect(reloaded.coverImage!.fileId, 'cover');
      expect(reloaded.galleryImages.map((i) => i.fileId).toList(), [
        'p1',
        'p2',
      ]);
    });

    test('a legacy document re-saved keeps its images as the gallery', () {
      final legacy = Project.fromMap(
        doc(images: [imageMap('a'), imageMap('b')]),
      );

      // Mirrors what the upload screen does when it saves an edited legacy
      // project without the owner touching any image.
      final images = [legacy.coverImage!, ...legacy.galleryImages];
      final resaved = Project(
        id: legacy.id,
        title: legacy.title,
        shortDescription: legacy.shortDescription,
        description: legacy.description,
        category: legacy.category,
        projectType: legacy.projectType,
        price: legacy.price,
        websiteUrl: legacy.websiteUrl,
        features: legacy.features,
        technologies: legacy.technologies,
        images: images,
        homeImage: legacy.coverImage,
        previewImages: legacy.galleryImages,
        hasExplicitPreviews: true,
        demoVideo: legacy.demoVideo,
        available: legacy.available,
        published: legacy.published,
        isOwner: legacy.isOwner,
        createdBy: legacy.createdBy,
        createdAt: legacy.createdAt,
        updatedAt: legacy.updatedAt,
      );

      expect(resaved.coverImage!.fileId, 'a');
      expect(resaved.galleryImages.map((i) => i.fileId), ['b']);
      // Nothing was dropped: 1 cover + 1 preview == the 2 legacy images.
      expect(resaved.images.length, 2);
    });
  });
}
