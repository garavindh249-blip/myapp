// Widget tests for the run-guide section of the owner (admin) upload form:
// helper text, soft limit + counter + validator, preview toggle, edit prefill
// and the overwrite confirmation dialog.
//
// ProjectUploadScreen only touches Firebase when saving, so every interaction
// below is safe to drive in a plain widget test under a ProviderScope.

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:myapp/constants/project_constants.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/presentation/screens/project_upload_screen.dart';
import 'package:myapp/features/collection/presentation/widgets/run_guide_section.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart';

class FakeUser extends Fake implements User {
  final String? _email;
  FakeUser({String? email}) : _email = email ?? 'garavindh249@gmail.com';
  @override
  String? get email => _email;
  @override
  bool get emailVerified => true;
  @override
  Future<String> getIdToken([bool forceRefresh = false]) async => 'token';
}

Project _project({
  String runGuideWindows = '',
  String runGuideLinux = '',
}) {
  final now = DateTime(2026);
  return Project(
    id: 'p1',
    title: 'Test Project',
    shortDescription: 'Short',
    description: 'Description',
    category: 'Web Project',
    projectType: 'School Project',
    price: 0,
    websiteUrl: 'https://example.com',
    features: const [],
    technologies: const ['Flutter'],
    images: const [],
    demoVideo: null,
    available: true,
    published: true,
    isOwner: true,
    createdBy: 'owner',
    createdAt: now,
    updatedAt: now,
    runGuideWindows: runGuideWindows,
    runGuideLinux: runGuideLinux,
  );
}

Future<void> _pumpForm(WidgetTester tester, {Project? editing}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(FakeUser())),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: ProjectUploadScreen(editingProject: editing),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _field(String key) => find.descendant(
  of: find.byKey(Key(key)),
  matching: find.byType(TextFormField),
);

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('step-format helper text appears under BOTH guide fields', (
    tester,
  ) async {
    await _pumpForm(tester);

    expect(find.text(kRunGuideStepFormatHelper), findsNWidgets(2));
  });

  testWidgets('soft limit keeps a live counter and blocks save past 10000', (
    tester,
  ) async {
    await _pumpForm(tester);

    await tester.enterText(
      _field('runGuideWindowsField'),
      'a' * (maxRunGuideChars + 1),
    );
    await tester.pump();

    // Soft limit: the 10001st character is kept, the counter still reports it.
    expect(find.text('10001/$maxRunGuideChars'), findsOneWidget);

    await tester.ensureVisible(find.text('Save Project'));
    await tester.tap(find.text('Save Project'));
    await tester.pumpAndSettle();

    expect(
      find.text('Run guide must be $maxRunGuideChars characters or fewer'),
      findsOneWidget,
    );
  });

  testWidgets('preview toggle renders RunGuideSection with typed text', (
    tester,
  ) async {
    await _pumpForm(tester);

    await tester.enterText(
      _field('runGuideWindowsField'),
      'Step 1 – Extract ZIP\n```\nunzip index.zip\n```',
    );
    await tester.pump();

    // Toggle Preview switch
    await tester.ensureVisible(find.byType(SwitchListTile));
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(find.byType(RunGuideSection), findsAtLeastNWidgets(1));
    await tester.tap(find.text('How to run this project').last);
    await tester.pumpAndSettle();
    expect(find.text('Extract ZIP'), findsOneWidget);
  });

  testWidgets('editing an existing project prefills both guide fields', (
    tester,
  ) async {
    final proj = _project(
      runGuideWindows: 'Windows instructions here',
      runGuideLinux: 'Windows instructions here',
    );

    await _pumpForm(tester, editing: proj);

    expect(find.text('Windows instructions here'), findsNWidgets(2));
    await tester.ensureVisible(find.text('25 / 10000 characters').last);
    expect(find.text('25 / 10000 characters'), findsNWidgets(2));
  });

  testWidgets('insert-template button asks for confirmation when fields have content', (
    tester,
  ) async {
    await _pumpForm(tester);

    // Type something in Windows guide first
    await tester.enterText(_field('runGuideWindowsField'), 'Existing custom text');
    await tester.pump();

    // Tap insert standard guide button
    await tester.ensureVisible(find.text('Insert static website guide'));
    await tester.tap(find.text('Insert static website guide'));
    await tester.pumpAndSettle();

    // Overwrite confirmation dialog should appear
    expect(find.text('Overwrite existing guides?'), findsOneWidget);

    // Tap Replace
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();

    // Dialog dismissed and text replaced with standard guide
    expect(find.text('Overwrite existing guides?'), findsNothing);
    expect(find.textContaining('Step 1 – Extract ZIP Folder'), findsAtLeastNWidgets(1));
  });

  testWidgets('insert-template button inserts immediately when fields are empty', (
    tester,
  ) async {
    await _pumpForm(tester);

    // Tap insert standard guide button (fields are empty)
    await tester.ensureVisible(find.text('Insert static website guide'));
    await tester.tap(find.text('Insert static website guide'));
    await tester.pumpAndSettle();

    // No dialog, text inserted directly
    expect(find.text('Overwrite existing guides?'), findsNothing);
    expect(find.textContaining('Step 1 – Extract ZIP Folder'), findsAtLeastNWidgets(1));
  });

  testWidgets('new project: unselected domain shows validator error', (
    tester,
  ) async {
    await _pumpForm(tester);

    await tester.enterText(_field('runGuideWindowsField'), 'Step 1 – Do this');
    await tester.pump();

    await tester.ensureVisible(find.text('Save Project'));
    await tester.tap(find.text('Save Project'));
    await tester.pumpAndSettle();

    expect(find.text('Please select a domain'), findsOneWidget);
  });

  testWidgets('new project: explicit "Other" domain passes validation', (
    tester,
  ) async {
    await _pumpForm(tester);

    // Open Domain dropdown
    await tester.ensureVisible(find.text('Select a domain'));
    await tester.tap(find.text('Select a domain'));
    await tester.pumpAndSettle();

    // Tap "Other" in dropdown menu items
    await tester.tap(find.text('Other').last);
    await tester.pumpAndSettle();

    await tester.enterText(_field('runGuideWindowsField'), 'Step 1 – Do this');
    await tester.pump();

    await tester.ensureVisible(find.text('Save Project'));
    await tester.tap(find.text('Save Project'));
    await tester.pumpAndSettle();

    // Domain validation error should not be present
    expect(find.text('Please select a domain'), findsNothing);
  });
}
