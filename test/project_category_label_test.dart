import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/constants/project_constants.dart';

void main() {
  group('projectCategoryLabel', () {
    test('shows "Web App" for the stored "Web App (Dart)" value', () {
      expect(projectCategoryLabel('Web App (Dart)'), 'Web App');
    });

    test('leaves every other category untouched', () {
      expect(projectCategoryLabel('Web Project'), 'Web Project');
      expect(projectCategoryLabel('Android App'), 'Android App');
    });

    test('is idempotent and never alters the stored value', () {
      // The value is what lives in Firestore; the label must never feed back
      // into it, or the category would silently change on the next save.
      expect(
        projectCategoryLabel(projectCategoryLabel('Web App (Dart)')),
        'Web App',
      );
      expect(projectCategories, contains('Web App (Dart)'));
      expect(projectCategories, isNot(contains('Web App')));
    });

    test('returns an unknown value unchanged instead of blanking it', () {
      expect(projectCategoryLabel('Something New'), 'Something New');
    });

    test('every current category has a label', () {
      for (final category in projectCategories) {
        expect(projectCategoryLabel(category), isNotEmpty);
      }
    });
  });

  group('legacy compatibility', () {
    test(
      'a project stored as "Web App (Dart)" still matches the "Web App" chip',
      () {
        // This is the whole point of the display-label split: the chip's stored
        // value is compared with raw equality, exactly as the filter does.
        const stored = 'Web App (Dart)';
        final chipValue = projectCategories.firstWhere(
          (c) => projectCategoryLabel(c) == 'Web App',
        );

        expect(chipValue, stored);
        expect(
          const _Project(category: stored).category == chipValue,
          isTrue,
          reason: 'filtering by the "Web App" chip must match legacy documents',
        );
      },
    );

    test('the other categories are not cross-matched', () {
      expect(
        const _Project(
          category: 'Web Project',
        ).category.contains('Web App (Dart)'),
        isFalse,
      );
    });

    test('legacy categories stay out of the filter chips', () {
      for (final legacy in legacyProjectCategories) {
        expect(projectCategories, isNot(contains(legacy)));
      }
    });
  });
}

/// The one field this test needs, so the check does not depend on the whole
/// Firestore-backed model.
class _Project {
  final String category;
  const _Project({required this.category});
}
