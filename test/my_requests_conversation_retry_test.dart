// Widget tests for My Requests conversation action and retry functionality (Bug 11/13).

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/auth/auth_controller.dart'
    show AppUser, authStateProvider;
import 'package:myapp/features/chat/providers/chat_providers.dart';
import 'package:myapp/features/request/models/project_request.dart';
import 'package:myapp/features/request/presentation/widgets/my_requests_page.dart';
import 'package:myapp/features/request/providers/request_providers.dart';

ProjectRequest _createTestRequest({
  String id = 'req-1',
  String title = 'Custom Flutter App',
  String status = 'New',
  String? chatId = 'student-uid-1',
}) {
  return ProjectRequest(
    id: id,
    uid: 'student-uid-1',
    studentName: 'Test Student',
    college: 'Test College',
    department: 'CS',
    email: 'test@student.com',
    title: title,
    description: 'Need a custom app built with Flutter and Firebase.',
    finalSubmissionDate: Timestamp.fromDate(DateTime(2026, 6, 1)),
    status: status,
    chatId: chatId,
    createdAt: Timestamp.fromDate(DateTime(2026, 5, 1)),
    updatedAt: Timestamp.fromDate(DateTime(2026, 5, 1)),
  );
}

Widget _buildTestApp({
  required AsyncValue<List<ProjectRequest>> requestsAsync,
  String? currentUid = 'student-uid-1',
}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(
        (ref) => Stream<AppUser?>.value(
          currentUid == null ? null : AppUser(uid: currentUid),
        ),
      ),
      currentUidProvider.overrideWithValue(currentUid),
      myRequestsStreamProvider.overrideWith((ref) => requestsAsync.when(
            data: (data) => Stream.value(data),
            loading: () => const Stream.empty(),
            error: (e, st) => Stream.error(e, st),
          )),
    ],
    child: MaterialApp(
      home: MyRequestsPage(),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('request card displays status, details, and View Conversation button across statuses', (tester) async {
    final requests = [
      _createTestRequest(id: 'r1', title: 'App One', status: 'New'),
      _createTestRequest(id: 'r2', title: 'App Two', status: 'Accepted'),
      _createTestRequest(id: 'r3', title: 'App Three', status: 'Delivered'),
    ];

    await tester.pumpWidget(_buildTestApp(requestsAsync: AsyncData(requests)));
    await _settle(tester);

    expect(find.text('App One'), findsOneWidget);
    expect(find.text('App Two'), findsOneWidget);
    expect(find.text('App Three'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.text('Delivered'), findsOneWidget);

    expect(find.text('View Conversation'), findsNWidgets(3));
  });

  testWidgets('error state shows retry button and invalidates provider on tap', (tester) async {
    var invalidations = 0;

    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(
          (ref) => Stream<AppUser?>.value(AppUser(uid: 'student-uid-1')),
        ),
        currentUidProvider.overrideWithValue('student-uid-1'),
        myRequestsStreamProvider.overrideWith((ref) {
          invalidations++;
          return Stream.error('Network error', StackTrace.empty);
        }),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: MyRequestsPage()),
      ),
    );
    await _settle(tester);

    expect(find.text('Could not load your requests. Please try again.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    // Tap retry
    await tester.tap(find.text('Retry'));
    await tester.pump();

    // Provider should have been re-evaluated (invalidated)
    expect(invalidations, greaterThan(1));
  });

  testWidgets('missing chatId shows unavailable message when tapped', (tester) async {
    final requests = [
      _createTestRequest(id: 'r1', title: 'No Chat Request', chatId: null),
    ];

    await tester.pumpWidget(_buildTestApp(requestsAsync: AsyncData(requests)));
    await _settle(tester);

    expect(find.text('No Chat Request'), findsOneWidget);
    expect(find.text('View Conversation'), findsOneWidget);

    await tester.tap(find.text('View Conversation'));
    await tester.pump();

    expect(find.text('Conversation is not available for this request.'), findsOneWidget);
  });

  testWidgets('guest sees the login-aware empty state instead of personal requests',
      (tester) async {
    final requests = [
      _createTestRequest(id: 'r1', title: 'Guest Request'),
    ];

    await tester.pumpWidget(
      _buildTestApp(requestsAsync: AsyncData(requests), currentUid: null),
    );
    await _settle(tester);

    expect(find.text('Log in to track requests'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    // No personal rows are shown (or fabricated) for a guest.
    expect(find.text('Guest Request'), findsNothing);
    expect(find.text('View Conversation'), findsNothing);
  });
}
