import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/constants/project_constants.dart';

void main() {
  group('projectCategoryLabel', () {
    test('shows "Web App" for stored web categories', () {
      expect(projectCategoryLabel('Web Project'), 'Web App');
      expect(projectCategoryLabel('Web App (Dart)'), 'Web App');
      expect(projectCategoryLabel('PHP'), 'Web App');
    });

    test('shows "Android App" for stored android categories', () {
      expect(projectCategoryLabel('Android App'), 'Android App');
      expect(projectCategoryLabel('Mobile App'), 'Android App');
    });

    test('leaves template, python, java untouched', () {
      expect(projectCategoryLabel('Template'), 'Template');
      expect(projectCategoryLabel('Python'), 'Python');
      expect(projectCategoryLabel('Java'), 'Java');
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
      'legacy categories stay out of the filter chips',
      () {
        for (final legacy in legacyProjectCategories) {
          expect(projectCategories, isNot(contains(legacy)));
        }
      },
    );
  });
}
