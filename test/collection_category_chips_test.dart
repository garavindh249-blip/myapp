import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/core/theme/app_theme.dart';
import 'package:myapp/features/collection/presentation/widgets/app_category_chips.dart';

/// Every label and check icon a chip renders, in document order.
List<FilterChip> _chips(WidgetTester tester) => tester
    .widgetList<FilterChip>(find.byType(FilterChip))
    .toList(growable: false);

void main() {
  group('category filter contrast', () {
    testWidgets('a selected chip uses a light label on the filled background', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: AppCategoryChips(selected: 'Android App')),
        ),
      );

      final selected = _chips(tester).firstWhere((c) => c.selected == true);

      expect(selected.selectedColor, AppTheme.primary);
      expect(selected.checkmarkColor, Colors.white);
      expect(selected.labelStyle?.color, Colors.white);
    });

    testWidgets('an unselected chip keeps a dark label on a light background', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: AppCategoryChips(selected: 'Android App')),
        ),
      );

      final unselected = _chips(tester).firstWhere((c) => c.selected == false);

      expect(unselected.labelStyle?.color, AppTheme.textPrimary);
      expect(unselected.labelStyle?.color, isNot(Colors.white));
    });

    testWidgets('every chip declares an explicit label colour', (tester) async {
      // The regression: `labelStyle` had no colour, so the label inherited the
      // ambient text colour and became unreadable when selected.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: AppCategoryChips(selected: 'Web Project')),
        ),
      );

      for (final chip in _chips(tester)) {
        expect(chip.labelStyle?.color, isNotNull);
      }
    });

    testWidgets('labels and their selected states are readable together', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: AppCategoryChips(selected: 'Android App')),
        ),
      );

      final chips = _chips(tester);
      expect(chips.where((c) => c.selected).length, 1);
      expect(
        chips.where((c) => !c.selected).map((c) => c.labelStyle?.color),
        everyElement(AppTheme.textPrimary),
      );
    });
  });

  group('filter behaviour', () {
    testWidgets('tapping a chip reports the STORED value, not the label', (
      tester,
    ) async {
      String? reported;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: AppCategoryChips(
              selected: null,
              onSelected: (value) => reported = value,
            ),
          ),
        ),
      );

      // The chip the user sees as "Web App".
      await tester.tap(find.text('Web App'));
      await tester.pumpAndSettle();

      // The value compared against `selectedCategoryProvider` and stored in
      // Firestore must stay the legacy string.
      expect(reported, 'Web Project');
    });

    testWidgets('"All" clears the filter', (tester) async {
      String? reported = 'unchanged';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: AppCategoryChips(
              selected: 'Android App',
              onSelected: (value) => reported = value,
            ),
          ),
        ),
      );

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(reported, isNull);
    });

    testWidgets('the order and the set of categories are unchanged', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: AppCategoryChips(selected: null)),
        ),
      );

      final labels = _chips(
        tester,
      ).map((c) => (c.label as Text).data).toList(growable: false);

      expect(labels, ['All', 'Template', 'Web App', 'Android App']);
    });

    testWidgets('no nested horizontal scroll views', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: AppCategoryChips(selected: null)),
        ),
      );

      // The chip row used to wrap its own scroll view inside the caller's.
      expect(find.byType(SingleChildScrollView), findsNothing);
    });

    testWidgets('shows an "All" chip only when asked', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: AppCategoryChips(selected: null, showAll: false),
          ),
        ),
      );
      expect(find.text('All'), findsNothing);
    });
  });
}
