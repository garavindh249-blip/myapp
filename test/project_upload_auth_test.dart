// Unit tests for upload route authorization (F8)

import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:myapp/features/collection/presentation/screens/project_upload_screen.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart';

class FakeUser extends Fake implements User {
  final String? _email;
  final bool _emailVerified;

  FakeUser({String? email, bool emailVerified = true})
      : _email = email,
        _emailVerified = emailVerified;

  @override
  String? get email => _email;

  @override
  bool get emailVerified => _emailVerified;

  @override
  Future<String> getIdToken([bool forceRefresh = false]) async => 'token';
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('owner account can access upload screen successfully', (tester) async {
    final ownerUser = FakeUser(email: 'garavindh249@gmail.com');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(ownerUser)),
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

    await tester.tap(find.text('Open Upload'));
    await tester.pumpAndSettle();

    expect(find.text('Upload Project'), findsOneWidget);
    expect(find.text('Project Title *'), findsOneWidget);
  });

  testWidgets('non-owner user is rejected with snackbar and popped', (tester) async {
    final studentUser = FakeUser(email: 'student@example.com');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(studentUser)),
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

    await tester.tap(find.text('Open Upload'));
    await tester.pumpAndSettle();

    // Should show access denied snackbar
    expect(find.text('Access denied. Only project owners can upload or edit projects.'), findsOneWidget);
    // Should have popped back to home/button screen
    expect(find.text('Open Upload'), findsOneWidget);
  });

  testWidgets('loading auth state shows progress indicator without premature redirect', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream<User?>.fromFuture(Completer<User?>().future)),
        ],
        child: MaterialApp(
          home: ProjectUploadScreen(),
        ),
      ),
    );

    await tester.pump();

    // Should show CircularProgressIndicator while loading
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Access denied'), findsNothing);
  });
}
