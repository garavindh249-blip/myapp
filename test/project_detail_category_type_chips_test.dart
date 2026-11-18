import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:myapp/core/theme/app_theme.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/models/project_image.dart';
import 'package:myapp/features/collection/presentation/screens/project_detail_screen.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart';
import 'package:myapp/features/payments/data/payment_api.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';

Project _buildProject() {
  final now = DateTime(2026, 1, 1);
  return Project(
    id: 'project-1',
    title: 'Test Project',
    shortDescription: 'Short description',
    description: 'Long description',
    category: 'Android App',
    projectType: 'Final Year Project',
    price: 499,
    websiteUrl: '',
    features: const <String>[],
    technologies: const <String>[],
    images: const <ProjectImage>[],
    demoVideo: null,
    available: true,
    published: true,
    isOwner: false,
    createdBy: 'owner-1',
    createdAt: now,
    updatedAt: now,
    homeImage: null,
    archive: null,
    previewImages: const <ProjectImage>[],
  );
}

Widget _buildHarness(Project project, {required ThemeMode themeMode}) {
  return ProviderScope(
    overrides: [
      projectDetailProvider(
        project.id,
      ).overrideWith((ref) => Stream.value(project)),
      savedProjectProvider(
        project.id,
      ).overrideWith((ref) => Stream.value(false)),
      ownerStatusProvider.overrideWithValue(false),
      purchaseStatusProvider(
        project.id,
      ).overrideWith((ref) async => PurchaseStatus.none(project.id)),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      home: ProjectDetailScreen(projectId: project.id, initialProject: project),
    ),
  );
}

Chip _chipForLabel(WidgetTester tester, String label) {
  final chipFinder = find.ancestor(
    of: find.text(label),
    matching: find.byType(Chip),
  );
  expect(chipFinder, findsOneWidget);
  return tester.widget<Chip>(chipFinder);
}

Future<void> _pumpProjectDetail(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(widget);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Project detail category & type chips', () {
    testWidgets('category chip uses theme surface in dark mode', (
      tester,
    ) async {
      final project = _buildProject();
      await _pumpProjectDetail(
        tester,
        _buildHarness(project, themeMode: ThemeMode.dark),
      );

      final chip = _chipForLabel(tester, project.category);
      final scheme = AppTheme.dark.colorScheme;
      expect(chip.backgroundColor, scheme.surfaceContainer);
      expect(chip.backgroundColor, isNot(Colors.grey.shade200));
      expect(chip.backgroundColor, isNot(Colors.white));
      expect(chip.side, BorderSide(color: scheme.outlineVariant));
      expect(chip.shape, isA<StadiumBorder>());
      expect(chip.labelStyle?.color, scheme.onSurface);
    });

    testWidgets('type chip uses theme surface in dark mode', (tester) async {
      final project = _buildProject();
      await _pumpProjectDetail(
        tester,
        _buildHarness(project, themeMode: ThemeMode.dark),
      );

      final chip = _chipForLabel(tester, project.projectType);
      final scheme = AppTheme.dark.colorScheme;
      expect(chip.backgroundColor, scheme.surfaceContainer);
      expect(chip.backgroundColor, isNot(Colors.grey.shade200));
      expect(chip.backgroundColor, isNot(Colors.white));
      expect(chip.side, BorderSide(color: scheme.outlineVariant));
      expect(chip.shape, isA<StadiumBorder>());
      expect(chip.labelStyle?.color, scheme.onSurface);
    });

    testWidgets('both labels remain readable and icons visible in dark mode', (
      tester,
    ) async {
      final project = _buildProject();
      await _pumpProjectDetail(
        tester,
        _buildHarness(project, themeMode: ThemeMode.dark),
      );

      final categoryChip = find.widgetWithText(Chip, project.category);
      final typeChip = find.widgetWithText(Chip, project.projectType);
      expect(categoryChip, findsOneWidget);
      expect(typeChip, findsOneWidget);
      expect(
        find.descendant(
          of: categoryChip,
          matching: find.text(project.category),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: typeChip, matching: find.text(project.projectType)),
        findsOneWidget,
      );

      final categoryIcon = tester.widget<Icon>(
        find.descendant(
          of: categoryChip,
          matching: find.byIcon(Icons.label_outline),
        ),
      );
      final typeIcon = tester.widget<Icon>(
        find.descendant(of: typeChip, matching: find.byIcon(Icons.code)),
      );

      final scheme = AppTheme.dark.colorScheme;
      expect(categoryIcon.color, scheme.primary);
      expect(typeIcon.color, scheme.primary);
      expect(categoryIcon.size, 16);
      expect(typeIcon.size, 16);
    });

    testWidgets('neither chip has a white or light background in dark mode', (
      tester,
    ) async {
      final project = _buildProject();
      await _pumpProjectDetail(
        tester,
        _buildHarness(project, themeMode: ThemeMode.dark),
      );

      for (final label in <String>[project.category, project.projectType]) {
        final chip = _chipForLabel(tester, label);
        final bg = chip.backgroundColor;
        expect(bg, isNotNull);
        expect(bg, isNot(Colors.white));
        expect(bg, isNot(Colors.grey.shade200));
        expect(bg, isNot(const Color(0xFFFFFFFF)));
        // Dark theme surface container should be dark (low luminance).
        expect(bg!.computeLuminance(), lessThan(0.2));
      }
    });

    testWidgets('light mode renders chips with theme-aware styling', (
      tester,
    ) async {
      final project = _buildProject();
      await _pumpProjectDetail(
        tester,
        _buildHarness(project, themeMode: ThemeMode.light),
      );

      final scheme = AppTheme.light.colorScheme;
      for (final entry in <MapEntry<String, IconData>>[
        MapEntry(project.category, Icons.label_outline),
        MapEntry(project.projectType, Icons.code),
      ]) {
        final chip = _chipForLabel(tester, entry.key);
        expect(chip.backgroundColor, scheme.surfaceContainer);
        expect(chip.labelStyle?.color, scheme.onSurface);
        expect(chip.side, BorderSide(color: scheme.outlineVariant));

        final icon = tester.widget<Icon>(
          find.descendant(
            of: find.ancestor(
              of: find.text(entry.key),
              matching: find.byType(Chip),
            ),
            matching: find.byIcon(entry.value),
          ),
        );
        expect(icon.color, scheme.primary);
      }
    });

    testWidgets('sticky purchase bar shows price and purchase action', (
      tester,
    ) async {
      final project = _buildProject();
      await _pumpProjectDetail(
        tester,
        _buildHarness(project, themeMode: ThemeMode.light),
      );

      expect(find.text('₹499'), findsWidgets);
      expect(find.textContaining('Buy now'), findsOneWidget);
      expect(find.text('Message'), findsOneWidget);
    });
  });
}
