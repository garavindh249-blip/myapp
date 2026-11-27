// Widget tests for the empty-state CTAs on the Saved and Purchases pages.
//
// They pin the navigation contract: tapping "Browse projects" (empty Saved) or
// "Explore Projects" (empty Purchases) must return the user to the HomeShell
// (/home, Explore tab, bottom nav intact) and NOT to the standalone /collection
// route, which would drop them out of the shell and lose the bottom navigation.
//
// The router is a real GoRouter with the routes actually involved, and the
// provider overrides mirror test/phase6a_responsive_hubs_test.dart so HomeShell
// (all four tabs) can build without hitting Firestore.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:myapp/features/auth/auth_controller.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';
import 'package:myapp/features/chat/providers/chat_providers.dart';
import 'package:myapp/features/collection/collection_tab.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart'
    hide authStateProvider;
import 'package:myapp/features/home/home_shell.dart';
import 'package:myapp/features/notifications/models/app_notification.dart';
import 'package:myapp/features/notifications/providers/notification_center_providers.dart';
import 'package:myapp/features/notifications/presentation/widgets/push_permission_banner.dart';
import 'package:myapp/features/notifications/services/token_registration_service.dart';
import 'package:myapp/features/payments/data/download_store.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';
import 'package:myapp/features/payments/providers/purchases_providers.dart';
import 'package:myapp/features/profile/data/profile_providers.dart';
import 'package:myapp/features/profile/presentation/screens/my_purchases_page.dart';
import 'package:myapp/features/profile/presentation/screens/saved_projects_page.dart';
import 'package:myapp/features/request/models/project_request.dart';
import 'package:myapp/features/request/providers/request_providers.dart';

class _FakeDownloadStore extends DownloadStore {
  @override
  Future<DownloadRecord?> read({
    required String uid,
    required String projectId,
  }) async => null;

  @override
  Future<void> write({
    required String uid,
    required DownloadRecord record,
  }) async {}

  @override
  Future<void> remove({required String uid, required String projectId}) async {}
}

class _NoopPushRegistrationService implements PushRegistrationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<PushPermission> currentPermission() async => PushPermission.granted;

  @override
  Future<PushPermission> requestAndRegister() async => PushPermission.granted;

  @override
  Future<bool> registerSilently() async => true;
}

/// The full override set so HomeShell (all four tabs) builds without Firestore.
/// Mirrors test/phase6a_responsive_hubs_test.dart but empties Saved and
/// Purchases so the two empty-state CTAs are the content on screen.
List<Override> _emptyOverrides() {
  const uid = 'student-uid';
  final appUser = AppUser(
    uid: uid,
    email: 'student@example.com',
    displayName: 'Student',
  );

  final mockRequests = <ProjectRequest>[
    ProjectRequest(
      id: 'req-1',
      uid: uid,
      studentName: 'Student',
      college: 'Sample Institute of Technology',
      department: 'CSE',
      email: 'student@example.com',
      title: 'A project request',
      description: 'Please build a small app.',
      finalSubmissionDate: Timestamp.now(),
      status: 'New',
      createdAt: Timestamp.now(),
      updatedAt: Timestamp.now(),
    ),
  ];

  final mockChats = <ChatSummary>[
    ChatSummary(
      id: uid,
      studentUid: uid,
      studentName: 'Student',
      college: 'Sample Institute of Technology',
      department: 'CSE',
      lastMessageText: 'Hello',
      lastMessageAt: DateTime.now(),
      unreadForOwner: 0,
    ),
  ];

  return [
    ownerStatusProvider.overrideWithValue(false),
    userStatusProvider.overrideWithValue(true),
    currentUidProvider.overrideWithValue(uid),
    authStateProvider.overrideWith((ref) => Stream.value(appUser)),
    userProfileProvider.overrideWith(
      (ref) => Stream.value(
        UserProfile(
          name: 'Student',
          college: 'Sample Institute of Technology',
          department: 'CSE',
          email: 'student@example.com',
          photoUrl: null,
        ),
      ),
    ),
    unreadNotificationCountProvider.overrideWithValue(0),
    unreadTotalProvider.overrideWithValue(0),
    unseenRequestCountProvider.overrideWithValue(0),
    notificationsProvider.overrideWith((ref) => Stream.value(<AppNotification>[])),
    canLoadMoreNotificationsProvider.overrideWithValue(false),
    searchQueryProvider.overrideWith((ref) => ''),
    selectedCategoryProvider.overrideWith((ref) => null),
    // Empty collection: Explore shows "0 projects" so the shell still renders.
    filteredProjectsProvider.overrideWith(
      (ref) => AsyncValue<List<Project>>.data(const []),
    ),
    publishedProjectsProvider.overrideWith((ref) => Stream.value(<Project>[])),
    ownerProjectsProvider.overrideWith((ref) => Stream.value(<Project>[])),
    // Both empty: the two CTAs under test are the on-screen content.
    savedProjectIdsProvider.overrideWith((ref) => Stream.value(<String>{})),
    savedProjectsProvider.overrideWith((ref) async => <Project>[]),
    myPurchasesProvider.overrideWith((ref) async => <PurchasedProject>[]),
    downloadUserIdProvider.overrideWithValue(uid),
    downloadStoreProvider.overrideWithValue(_FakeDownloadStore()),
    projectFileExistsProvider.overrideWithValue((_) async => false),
    myRequestsStreamProvider.overrideWith((ref) => Stream.value(mockRequests)),
    ownerRequestsProvider.overrideWith((ref) => Stream.value(mockRequests)),
    visibleOwnerRequestsProvider.overrideWithValue(mockRequests),
    requestFilterProvider.overrideWith((ref) => null),
    requestSearchProvider.overrideWith((ref) => ''),
    requestSortByDeadlineProvider.overrideWith((ref) => false),
    requestStatusCountsProvider.overrideWithValue({'New': 1}),
    ownerInboxProvider.overrideWith((ref) => Stream.value(mockChats)),
    myChatProvider.overrideWith((ref) => Stream.value(mockChats.first)),
    pushRegistrationServiceProvider.overrideWithValue(
      _NoopPushRegistrationService(),
    ),
  ];
}

/// A real router with the routes actually involved, so `context.go` resolves.
GoRouter _router() {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(path: '/home', builder: (context, state) => HomeShell()),
      GoRoute(path: '/saved-projects', builder: (context, state) => SavedProjectsPage()),
      GoRoute(path: '/my-purchases', builder: (context, state) => MyPurchasesPage()),
      // Kept so we can assert the CTA did NOT land here.
      GoRoute(path: '/collection', builder: (context, state) => CollectionTab()),
    ],
  );
}

Future<GoRouter> _pumpApp(WidgetTester tester) async {
  final router = _router();

  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: _emptyOverrides(),
      child: MaterialApp.router(
        routerConfig: router,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF4F46E5),
            brightness: Brightness.light,
          ),
        ),
      ),
    ),
  );
  // Let HomeShell's IndexedStack + the empty-state async data settle.
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return router;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('empty Saved screen shows the browse CTA', (tester) async {
    final router = await _pumpApp(tester);
    router.push('/saved-projects');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('No saved projects yet'), findsOneWidget);
    expect(
      find.text('Save projects from Collection to find them here.'),
      findsOneWidget,
    );
    expect(find.text('Browse projects'), findsOneWidget);
  });

  testWidgets('Saved CTA returns to the HomeShell, not /collection', (
    tester,
  ) async {
    final router = await _pumpApp(tester);
    router.push('/saved-projects');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('Browse projects'), findsOneWidget);

    await tester.tap(find.text('Browse projects'));
    await tester.pumpAndSettle();

    // Landed back in the shell, not the standalone collection route.
    expect(router.state.matchedLocation, '/home');
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
    expect(find.text('Browse projects'), findsNothing);
  });

  testWidgets('Purchases CTA returns to the HomeShell', (tester) async {
    final router = await _pumpApp(tester);
    router.push('/my-purchases');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('No Purchases Yet'), findsOneWidget);
    expect(find.text('Explore Projects'), findsOneWidget);

    await tester.tap(find.text('Explore Projects'));
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/home');
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
    expect(find.text('Explore Projects'), findsNothing);
  });

  testWidgets('back navigation is consistent at the shell root', (tester) async {
    final router = await _pumpApp(tester);

    // At the shell root (/home, Explore tab) there is nothing to pop.
    expect(router.state.matchedLocation, '/home');
    expect(router.canPop(), false);

    // Pushing a profile sub-page makes it poppable again...
    router.push('/saved-projects');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(router.canPop(), true);

    // ...and popping it returns to the shell with the bottom nav restored.
    router.pop();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(router.state.matchedLocation, '/home');
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
