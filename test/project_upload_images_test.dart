// Tests for the cover / preview composition rules the admin form depends on.
//
// The upload screen itself is a ConsumerStatefulWidget that calls
// `FirebaseAuth.instance.currentUser`, `ImagePicker` and the Telegram Edge
// Function, so it cannot be pumped in a unit test — the same limitation
// documented in account_deletion_test.dart.
//
// What IS testable, and what actually protects the feature, is the pure logic
// the screen delegates to: the model's legacy/explicit mapping and the
// cover-first mirror it writes. Those are asserted here. The screen's own
// widget tree (drag handles, retry tiles) is left to manual verification.

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/models/project_image.dart';

ProjectImage _img(String id) => ProjectImage(
  fileId: id,
  thumbFileId: '${id}_t',
  fileName: '$id.jpg',
  size: 1,
);

void main() {
  group('legacyImageMirror', () {
    test('puts the cover first, then the previews in order', () {
      final mirror = Project.legacyImageMirror(_img('cover'), [
        _img('p1'),
        _img('p2'),
      ]);

      expect(mirror.map((i) => i.fileId).toList(), ['cover', 'p1', 'p2']);
    });

    test('a cover with no previews yields just the cover', () {
      final mirror = Project.legacyImageMirror(_img('cover'), const []);
      expect(mirror.map((i) => i.fileId), ['cover']);
    });

    test('an empty preview list never clears the cover', () {
      // The cover lives outside the preview list, so removing every preview
      // must leave the mirror holding exactly one image, not zero.
      final mirror = Project.legacyImageMirror(_img('cover'), const []);
      expect(mirror, isNotEmpty);
      expect(mirror.first.fileId, 'cover');
    });

    test('a null cover degrades to previews only', () {
      final mirror = Project.legacyImageMirror(null, [_img('p1')]);
      expect(mirror.map((i) => i.fileId), ['p1']);
    });

    test('null cover and no previews yields an empty mirror', () {
      expect(Project.legacyImageMirror(null, const []), isEmpty);
    });

    test('reordering previews cannot displace the cover', () {
      final previews = [_img('p1'), _img('p2'), _img('p3')];

      // Simulates a drag-reorder in the form: the preview list changes, the
      // cover is untouched because it is not part of it.
      final reordered = [previews[2], previews[0], previews[1]];
      final mirror = Project.legacyImageMirror(_img('cover'), reordered);

      expect(mirror.first.fileId, 'cover');
      expect(mirror.map((i) => i.fileId).toList(), ['cover', 'p3', 'p1', 'p2']);
    });

    test('removing a preview does not remove the cover from the mirror', () {
      final previews = [_img('p1'), _img('p2')];
      final afterRemoval = [previews.first];
      final mirror = Project.legacyImageMirror(_img('cover'), afterRemoval);

      expect(mirror.map((i) => i.fileId).toList(), ['cover', 'p1']);
    });

    test('the mirror is unmodifiable so a caller cannot corrupt it', () {
      final mirror = Project.legacyImageMirror(_img('cover'), [_img('p1')]);
      expect(() => mirror.add(_img('sneaky')), throwsUnsupportedError);
    });

    test('reusing an uploaded entry does not change the mirror', () {
      // Editing a project without touching an image must produce exactly the
      // same mirror, which is what makes the edit a zero-upload operation.
      final cover = _img('cover');
      final previews = [_img('p1'), _img('p2')];

      final before = Project.legacyImageMirror(cover, previews);
      final after = Project.legacyImageMirror(cover, List.of(previews));

      expect(
        after.map((i) => i.fileId).toList(),
        before.map((i) => i.fileId).toList(),
      );
    });
  });

  group('cover and preview stay separate through an edit', () {
    test('an edited legacy project keeps every image exactly once', () {
      final legacy = Project(
        id: 'p1',
        title: 't',
        shortDescription: 's',
        description: 'd',
        category: 'Web App (Dart)',
        projectType: 'Mini Project',
        price: 1,
        websiteUrl: 'https://example.com',
        features: const [],
        technologies: const [],
        images: [_img('a'), _img('b'), _img('c')],
        demoVideo: null,
        available: true,
        published: true,
        isOwner: true,
        createdBy: 'owner',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      // What the form does on open: cover = coverImage, previews = galleryImages.
      final cover = legacy.coverImage;
      final previews = legacy.galleryImages;

      expect(cover!.fileId, 'a');
      expect(previews.map((i) => i.fileId).toList(), ['b', 'c']);

      // What the form does on save with nothing touched.
      final mirror = Project.legacyImageMirror(cover, previews);
      expect(mirror.map((i) => i.fileId).toList(), ['a', 'b', 'c']);
      expect(
        mirror.length,
        legacy.images.length,
        reason: 'nothing gained, nothing lost',
      );
    });

    test('replacing the cover leaves the previews untouched', () {
      final previews = [_img('p1'), _img('p2')];
      final mirror = Project.legacyImageMirror(_img('newCover'), previews);

      expect(mirror.first.fileId, 'newCover');
      expect(mirror.skip(1).map((i) => i.fileId).toList(), ['p1', 'p2']);
    });

    test('a project saved with no previews still has a cover', () {
      final mirror = Project.legacyImageMirror(_img('cover'), const []);
      final project = Project(
        id: 'p1',
        title: 't',
        shortDescription: 's',
        description: 'd',
        category: 'Web App (Dart)',
        projectType: 'Mini Project',
        price: 1,
        websiteUrl: 'https://example.com',
        features: const [],
        technologies: const [],
        images: mirror,
        homeImage: _img('cover'),
        previewImages: const [],
        hasExplicitPreviews: true,
        demoVideo: null,
        available: true,
        published: true,
        isOwner: true,
        createdBy: 'owner',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      expect(project.coverImage!.fileId, 'cover');
      expect(project.galleryImages, isEmpty);
      expect(project.images.length, 1);
    });
  });
}
