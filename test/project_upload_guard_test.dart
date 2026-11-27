import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/presentation/screens/project_upload_screen.dart';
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

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('empty form back navigates away without dialog', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(FakeUser())),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ProjectUploadScreen()),
                  ),
                  child: const Text('Open Upload'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Open upload screen
    await tester.tap(find.text('Open Upload'));
    await tester.pumpAndSettle();

    expect(find.text('Upload Project'), findsOneWidget);

    // Tap AppBar back button (no changes made)
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    // Should have popped back to home/button screen without dialog
    expect(find.text('Open Upload'), findsOneWidget);
    expect(find.text('Upload Project'), findsNothing);
  });

  testWidgets('modified form back shows discard dialog, Stay preserves data, Discard leaves', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(FakeUser())),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ProjectUploadScreen()),
                  ),
                  child: const Text('Open Upload'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Open upload screen
    await tester.tap(find.text('Open Upload'));
    await tester.pumpAndSettle();

    // Modify title
    final titleField = find.descendant(
      of: find.byType(TextFormField).first,
      matching: find.byType(EditableText),
    );
    await tester.enterText(titleField, 'My New Project Title');
    await tester.pump();

    // Tap AppBar back button
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    // Discard dialog should appear
    expect(find.text('Discard changes?'), findsOneWidget);

    // Tap 'Stay'
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();

    // Dialog dismissed, still on upload screen with title preserved
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Upload Project'), findsOneWidget);
    expect(find.text('My New Project Title'), findsOneWidget);

    // Tap back again
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    // Tap 'Discard'
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    // Popped back to initial screen
    expect(find.text('Open Upload'), findsOneWidget);
    expect(find.text('Upload Project'), findsNothing);
  });

  testWidgets('editing existing project without changes pops without dialog', (tester) async {
    final now = DateTime(2026);
    final project = Project(
      id: 'p1',
      title: 'Existing Project',
      shortDescription: 'short',
      description: 'full',
      category: 'Web Project',
      projectType: 'School Project',
      price: 100,
      websiteUrl: 'https://example.com',
      features: const [],
      technologies: const ['HTML'],
      images: const [],
      demoVideo: null,
      available: true,
      published: true,
      isOwner: true,
      createdBy: 'owner-uid',
      createdAt: now,
      updatedAt: now,
      runGuideWindows: '',
      runGuideLinux: '',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(FakeUser())),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ProjectUploadScreen(editingProject: project)),
                  ),
                  child: const Text('Open Edit'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Edit'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Project'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.text('Open Edit'), findsOneWidget);
    expect(find.text('Edit Project'), findsNothing);
  });
}
