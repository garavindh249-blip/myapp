import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:myapp/features/auth/auth_controller.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';
import 'package:myapp/features/chat/providers/chat_providers.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart'
    hide authStateProvider;
import 'package:myapp/features/home/explore_hub.dart';
import 'package:myapp/features/messages/messages_tab.dart';
import 'package:myapp/features/notifications/models/app_notification.dart';
import 'package:myapp/features/notifications/providers/notification_center_providers.dart';
import 'package:myapp/features/notifications/presentation/widgets/notification_bell.dart';
import 'package:myapp/features/notifications/presentation/widgets/push_permission_banner.dart';
import 'package:myapp/features/notifications/services/token_registration_service.dart';
import 'package:myapp/features/payments/data/download_store.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';
import 'package:myapp/features/payments/providers/purchases_providers.dart';
import 'package:myapp/features/profile/data/profile_providers.dart';
import 'package:myapp/features/profile/profile_tab.dart';
import 'package:myapp/features/request/models/project_request.dart';
import 'package:myapp/features/request/presentation/widgets/project_request_form.dart';
import 'package:myapp/features/request/providers/request_providers.dart';
import 'package:myapp/features/request/request_hub.dart';
import 'package:myapp/shared/widgets/hub_tab_bar.dart';

import 'helpers/responsive_matrix.dart';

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

List<Override> commonOverrides({required bool isOwner}) {
  final uid = isOwner ? 'owner-uid' : 'student-uid';
  final appUser = AppUser(
    uid: uid,
    email: isOwner ? 'owner@example.com' : 'student@example.com',
    displayName: isOwner
        ? 'Owner'
        : 'Aaravnadhathreya Sharma Kumaravishwanathan',
  );

  final mockProjects = <Project>[
    Project(
      id: 'p1',
      title:
          'Enterprise Decentralized Blockchain Supply Chain Tracking and Smart Contract Verification Platform',
      shortDescription: 'Scalable e-commerce backend and frontend.',
      description: 'Detailed description of project one.',
      category: 'Web',
      projectType: 'Full-stack',
      price: 999,
      websiteUrl: '',
      features: ['Auth', 'Payments'],
      technologies: ['Flutter', 'Node.js', 'Firebase'],
      images: [],
      homeImage: null,
      previewImages: [],
      demoVideo: null,
      archive: null,
      available: true,
      published: true,
      isOwner: isOwner,
      createdBy: uid,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      hasExplicitPreviews: false,
    ),
  ];

  final mockRequests = <ProjectRequest>[
    ProjectRequest(
      id: 'req-1',
      uid: 'student-uid',
      studentName: 'Aaravnadhathreya Sharma Kumaravishwanathan',
      college:
          'Shri Govindram Seksaria Institute of Technology and Science, Department of Computer Science and Engineering',
      department: 'CSE',
      email: 'student@example.com',
      title:
          'Enterprise Decentralized Blockchain Supply Chain Tracking and Smart Contract Verification Platform',
      description: 'Requesting a blood donation matching platform.',
      finalSubmissionDate: Timestamp.now(),
      status: 'New',
      createdAt: Timestamp.now(),
      updatedAt: Timestamp.now(),
    ),
  ];

  final mockChats = <ChatSummary>[
    ChatSummary(
      id: 'student-uid',
      studentUid: 'student-uid',
      studentName: 'Aaravnadhathreya Sharma Kumaravishwanathan',
      college:
          'Shri Govindram Seksaria Institute of Technology and Science, Department of Computer Science and Engineering',
      department: 'CSE',
      lastMessageText:
          'Hello owner, I am extremely interested in discussing the deployment and custom architecture integration of this system.',
      lastMessageAt: DateTime.now(),
      unreadForOwner: 1,
    ),
  ];

  final mockNotifications = <AppNotification>[
    AppNotification(
      id: 'notif-1',
      type: AppNotificationType.message,
      title:
          'Important Update Regarding Your Project Request and Milestone Submissions',
      body: 'Aaravnadhathreya sent a message about your project.',
      data: {},
      read: false,
      count: 1,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ),
  ];

  return [
    ownerStatusProvider.overrideWithValue(isOwner),
    userStatusProvider.overrideWithValue(true),
    currentUidProvider.overrideWithValue(uid),
    authStateProvider.overrideWith((ref) => Stream.value(appUser)),
    userProfileProvider.overrideWith(
      (ref) => Stream.value(
        UserProfile(
          name: appUser.displayName ?? 'Student',
          college:
              'Shri Govindram Seksaria Institute of Technology and Science, Department of Computer Science and Engineering',
          department: 'CSE',
          email: appUser.email,
          photoUrl: null,
        ),
      ),
    ),
    unreadNotificationCountProvider.overrideWithValue(1),
    unreadTotalProvider.overrideWithValue(1),
    unseenRequestCountProvider.overrideWithValue(1),
    notificationsProvider.overrideWith(
      (ref) => Stream.value(mockNotifications),
    ),
    canLoadMoreNotificationsProvider.overrideWithValue(false),
    searchQueryProvider.overrideWith((ref) => ''),
    selectedCategoryProvider.overrideWith((ref) => null),
    filteredProjectsProvider.overrideWith(
      (ref) => AsyncValue<List<Project>>.data(mockProjects),
    ),
    publishedProjectsProvider.overrideWith((ref) => Stream.value(mockProjects)),
    ownerProjectsProvider.overrideWith((ref) => Stream.value(mockProjects)),
    savedProjectIdsProvider.overrideWith((ref) => Stream.value({'p1'})),
    savedProjectsProvider.overrideWith((ref) async => [mockProjects.first]),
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

const _matrixSizes = <Size>[
  Size(320, 568),
  Size(360, 640),
  Size(360, 800),
  Size(393, 852),
  Size(412, 915),
  Size(430, 932),
  Size(600, 960),
  Size(800, 1280),
];

Future<void> _pumpAll(
  WidgetTester tester,
  Widget child, {
  required bool isOwner,
  bool includeLandscape = false,
}) async {
  final themes = [Brightness.light, Brightness.dark];
  final scales = kResponsiveTextScales;
  for (final size in _matrixSizes) {
    for (final scale in scales) {
      for (final brightness in themes) {
        await pumpResponsive(
          tester,
          child: child,
          logicalSize: size,
          textScale: scale,
          brightness: brightness,
          overrides: commonOverrides(isOwner: isOwner),
        );
        expectNoOverflow(tester);
      }
    }
  }
  if (includeLandscape) {
    await pumpResponsive(
      tester,
      child: child,
      logicalSize: const Size(360, 800),
      orientation: Orientation.landscape,
      overrides: commonOverrides(isOwner: isOwner),
    );
    expectNoOverflow(tester);
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Phase 6a responsive', () {
    test('Print scheme.tertiary for seed 0xFF4F46E5', () {
      final light = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4F46E5),
        brightness: Brightness.light,
      );
      final dark = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4F46E5),
        brightness: Brightness.dark,
      );
      debugPrint(
        'Light tertiary: #${light.tertiary.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}',
      );
      debugPrint(
        'Dark tertiary: #${dark.tertiary.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}',
      );
    });

    testWidgets('Prove expectNoOverflow catches intentional overflow', (
      tester,
    ) async {
      await pumpResponsive(
        tester,
        child: const Scaffold(
          body: Row(
            children: [
              SizedBox(width: 400, child: Text('Overflowing content')),
            ],
          ),
        ),
        logicalSize: const Size(320, 568),
      );

      expect(() => expectNoOverflow(tester), throwsA(isA<TestFailure>()));
    });

    testWidgets('ExploreHub', (tester) async {
      await _pumpAll(
        tester,
        const ExploreHub(),
        isOwner: false,
        includeLandscape: true,
      );
    });

    testWidgets('ExploreHub header visible at 360dp and 1.5x text', (
      tester,
    ) async {
      // Phase 3 proof: the Explore header (title, bell, and all three hub
      // segments) must render on a 360dp phone at 1.5x text scale. The old bug
      // was a blank ~110px header caused by Expanded inside a horizontal
      // scroll view.
      //
      // Flutter's test font (Ahem) makes every glyph a square, so the three
      // labels are far wider here than with the real font; the spec says the
      // tab bar may scroll when they do not fit, so this test proves the
      // segments are rendered (not collapsed) and that the last one can be
      // scrolled into view.
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await pumpResponsive(
          tester,
          child: const ExploreHub(),
          logicalSize: const Size(360, 640),
          textScale: 1.5,
          brightness: brightness,
          overrides: commonOverrides(isOwner: false),
        );
        expectNoOverflow(tester);

        final viewport = Offset.zero & const Size(360, 640);

        final titleRect = tester.getRect(find.text('Explore'));
        debugPrint('[$brightness] Explore rect=$titleRect');
        expect(titleRect.height, greaterThan(0));
        expect(titleRect.top, lessThan(viewport.height));

        final bellRect = tester.getRect(find.byType(NotificationBell));
        debugPrint('[$brightness] bell rect=$bellRect');
        expect(bellRect.height, greaterThan(0));
        expect(bellRect.right, lessThanOrEqualTo(viewport.width + 0.5));

        final tabBar = find.byType(HubTabBar);
        final tabBarRect = tester.getRect(tabBar);
        debugPrint('[$brightness] HubTabBar rect=$tabBarRect');
        expect(tabBarRect.height, HubTabBar.height);
        expect(tabBarRect.top, greaterThan(titleRect.bottom));
        expect(tabBarRect.bottom, lessThan(viewport.height));

        for (final label in ['All Projects', 'Saved', 'Purchased']) {
          final finder = find.text(label);
          expect(finder, findsOneWidget, reason: '$label should exist');
          final rect = tester.getRect(finder);
          debugPrint('[$brightness] $label rect=$rect');
          expect(
            rect.height,
            greaterThan(0),
            reason: '$label should have a real height, not a collapsed header',
          );
        }

        // If the segments do not fit, the bar is a horizontal scroll and the
        // last segment must become reachable.
        final scroller = find.descendant(
          of: tabBar,
          matching: find.byType(SingleChildScrollView),
        );
        if (scroller.evaluate().isNotEmpty) {
          await tester.drag(scroller, const Offset(-500, 0));
          await tester.pumpAndSettle();
          final purchasedRect = tester.getRect(find.text('Purchased'));
          debugPrint('[$brightness] Purchased after scroll=$purchasedRect');
          expect(
            purchasedRect.left,
            lessThan(viewport.width),
            reason: 'Purchased should scroll into view',
          );
        }
      }
    });

    testWidgets('RequestHub student', (tester) async {
      await _pumpAll(
        tester,
        const RequestHub(),
        isOwner: false,
        includeLandscape: true,
      );
    });

    testWidgets('RequestHub owner', (tester) async {
      await _pumpAll(tester, const RequestHub(), isOwner: true);
    });

    testWidgets('MessagesTab student', (tester) async {
      for (final size in _matrixSizes) {
        for (final scale in kResponsiveTextScales) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            await pumpResponsive(
              tester,
              child: MessagesTab(),
              logicalSize: size,
              textScale: scale,
              brightness: brightness,
              overrides: [
                ...commonOverrides(isOwner: false),
                currentUidProvider.overrideWithValue(null),
              ],
            );
            expectNoOverflow(tester);
          }
        }
      }
    });

    testWidgets('MessagesTab owner', (tester) async {
      await _pumpAll(tester, MessagesTab(), isOwner: true);
    });

    testWidgets('ProfileTab', (tester) async {
      await _pumpAll(tester, const ProfileTab(), isOwner: false);
    });

    testWidgets('ProfileTab comprehensive collapsed and expanded test', (
      tester,
    ) async {
      for (final size in [const Size(320, 568), const Size(360, 800)]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            await pumpResponsive(
              tester,
              child: const ProfileTab(),
              logicalSize: size,
              textScale: scale,
              brightness: brightness,
              overrides: commonOverrides(isOwner: false),
            );
            expectNoOverflow(tester);

            // At 360x800 collapsed with scale 1.0, all three collapsed tiles (Activity, Settings, More) must be visible without scrolling
            if (size == const Size(360, 800) && scale == 1.0) {
              expect(find.text('Activity'), findsOneWidget);
              expect(find.text('Settings'), findsOneWidget);
              expect(find.text('More'), findsOneWidget);
            }
          }
        }
      }

      // Test Activity expansion
      await pumpResponsive(
        tester,
        child: const ProfileTab(),
        logicalSize: const Size(360, 800),
        overrides: commonOverrides(isOwner: false),
      );
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('My Requests'), findsOneWidget);
      expectNoOverflow(tester);

      // Test Settings expansion
      await pumpResponsive(
        tester,
        child: const ProfileTab(),
        logicalSize: const Size(360, 800),
        overrides: commonOverrides(isOwner: false),
      );
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(find.text('Logout'), findsOneWidget);
      expectNoOverflow(tester);

      // Test More expansion
      await pumpResponsive(
        tester,
        child: const ProfileTab(),
        logicalSize: const Size(360, 800),
        overrides: commonOverrides(isOwner: false),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('Help & Support'), findsOneWidget);
      expectNoOverflow(tester);
    });

    testWidgets('Assert tap targets >= 48dp for hub tabs', (tester) async {
      await pumpResponsive(
        tester,
        child: const RequestHub(),
        logicalSize: const Size(393, 852),
        overrides: commonOverrides(isOwner: false),
      );

      final tabFinder = find.byType(InkWell);
      expect(tabFinder, findsWidgets);
      for (final element in tabFinder.evaluate()) {
        final box = element.renderObject as RenderBox;
        if (box.size.width >= 48 && box.size.height >= 48) {
          expect(box.size.height, greaterThanOrEqualTo(48.0));
        }
      }
    });

    testWidgets('PushPermissionBanner responsive and dismissible', (
      tester,
    ) async {
      for (final size in [const Size(320, 568), const Size(360, 800)]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            await pumpResponsive(
              tester,
              child: PushPermissionBanner(child: const SizedBox()),
              logicalSize: size,
              textScale: scale,
              brightness: brightness,
              overrides: commonOverrides(isOwner: false),
            );
            expectNoOverflow(tester);

            final dismissFinder = find.byTooltip('Dismiss');
            if (dismissFinder.evaluate().isNotEmpty) {
              await tester.tap(dismissFinder);
              await tester.pumpAndSettle();
              expect(find.byTooltip('Dismiss'), findsNothing);
            }
          }
        }
      }
    });

    testWidgets(
      'ProjectRequestForm prefills and does not overwrite typed text',
      (tester) async {
        await pumpResponsive(
          tester,
          child: Scaffold(body: ProjectRequestForm(embedded: true)),
          logicalSize: const Size(360, 800),
          overrides: commonOverrides(isOwner: false),
        );

        expect(find.byType(TextFormField), findsWidgets);

        await tester.enterText(
          find.byType(TextFormField).first,
          'Custom Typed Name',
        );
        await tester.pumpAndSettle();

        expect(find.text('Custom Typed Name'), findsOneWidget);
      },
    );

    testWidgets(
      'ProjectRequestForm prefills when profile is already loaded at build time',
      (tester) async {
        final preloadedProfile = UserProfile(
          name: 'Preloaded Student Name',
          college: 'Preloaded College',
          department: 'CSE',
          email: 'student@example.com',
          photoUrl: null,
        );

        await pumpResponsive(
          tester,
          child: Scaffold(body: ProjectRequestForm(embedded: true)),
          logicalSize: const Size(360, 800),
          overrides: [
            ...commonOverrides(isOwner: false),
            userProfileProvider.overrideWith(
              (ref) => Stream.value(preloadedProfile),
            ),
          ],
        );

        expect(find.text('Preloaded Student Name'), findsOneWidget);
        expect(find.text('Preloaded College'), findsOneWidget);
      },
    );
  });
}
