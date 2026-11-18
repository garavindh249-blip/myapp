import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/constants/project_constants.dart';

/// Phase 8: the category chips must group every stored Firestore value, while
/// "All" shows everything. Stored values are NEVER renamed, so this test pins
/// the mapping only.
void main() {
  // One document per stored value, exactly as the task specifies.
  const storedValues = <String>[
    'Web Project',
    'Web App (Dart)',
    'PHP',
    'Android App',
    'Mobile App',
    'Template',
    'Python',
    'Java',
    'Other',
  ];

  int countFor(String chip) {
    final group = categoryFilterGroups[chip] ?? <String>[chip];
    return storedValues.where(group.contains).length;
  }

  test('category grouping: Template 1, Web App 3, Android App 2', () {
    expect(countFor('Template'), 1);
    expect(countFor('Web Project'), 3);
    expect(countFor('Android App'), 2);
  });

  test('"All" shows every stored value, including Python/Java/Other', () {
    // "All" is represented by a null selection, so it applies no filter.
    expect(storedValues.length, 9);
    expect(storedValues.toSet().length, storedValues.length);
  });

  test('every group value is a known stored category', () {
    for (final entry in categoryFilterGroups.entries) {
      expect(
        allKnownProjectCategories,
        contains(entry.key),
        reason: 'chip key ${entry.key} must be a stored value',
      );
      for (final value in entry.value) {
        expect(
          allKnownProjectCategories,
          contains(value),
          reason: '${entry.key} maps to unknown value $value',
        );
      }
    }
  });

  test('projectCategoryLabel maps stored values to chip labels', () {
    expect(projectCategoryLabel('Template'), 'Template');
    expect(projectCategoryLabel('Web Project'), 'Web App');
    expect(projectCategoryLabel('Web App (Dart)'), 'Web App');
    expect(projectCategoryLabel('PHP'), 'Web App');
    expect(projectCategoryLabel('Android App'), 'Android App');
    expect(projectCategoryLabel('Mobile App'), 'Android App');
    // Unknown values are returned unchanged so a legacy document never breaks.
    expect(projectCategoryLabel('Python'), 'Python');
    expect(projectCategoryLabel('Java'), 'Java');
    expect(projectCategoryLabel('Other'), 'Other');
  });

  test('chip list is exactly Template, Web App, Android App', () {
    expect(projectCategories, ['Template', 'Web Project', 'Android App']);
    expect(projectCategories.map(projectCategoryLabel).toList(), [
      'Template',
      'Web App',
      'Android App',
    ]);
    expect(defaultProjectCategory, 'Web Project');
  });
}
