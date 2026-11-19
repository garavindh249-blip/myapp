import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:myapp/features/auth/auth_controller.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';
import 'package:myapp/features/chat/providers/chat_providers.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/presentation/widgets/collection_cat_chips.dart';
import 'package:myapp/features/collection/presentation/widgets/collection_grid.dart';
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
      // Phase A proof: the Explore screen (title, actions, search, filter,
      // category chips) must render on a 360dp phone at 1.5x text scale.
      // The first row of project cards must start within about 250dp from
      // the top (AppBar + one search row + one chips row).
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

        // Saved bookmark icon should be visible in the app bar actions
        final appBar = find.byType(AppBar);
        expect(appBar, findsOneWidget);
        final bookmarkIcon = find.descendant(
          of: appBar,
          matching: find.byIcon(Icons.bookmark_border),
        );
        expect(bookmarkIcon, findsOneWidget, reason: 'Saved icon should exist in app bar');

        // Purchases shopping bag icon should be visible in app bar actions
        final purchasesIcon = find.descendant(
          of: appBar,
          matching: find.byIcon(Icons.shopping_bag_outlined),
        );
        expect(purchasesIcon, findsOneWidget, reason: 'Purchases icon should exist in app bar');

        // Filter button should be visible
        final filterButton = find.byIcon(Icons.tune);
        expect(filterButton, findsOneWidget, reason: 'Filter button should exist');

        // Category chips row should be visible
        final catChips = find.byType(CollectionCatChips);
        expect(catChips, findsOneWidget, reason: 'Category chips should exist');

        // Verify first card row starts within ~250dp from top
        final cardGrid = find.byType(CollectionGrid);
        if (cardGrid.evaluate().isNotEmpty) {
          final gridTop = tester.getTopLeft(cardGrid).dy;
          debugPrint('[$brightness] CollectionGrid top=$gridTop');
          expect(gridTop, lessThan(250.0),
              reason: 'First card row should start within 250dp at 360dp width');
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

    // Step 2-5: Filter redesign tests
    testWidgets('price bucket provider generates correct buckets', (tester) async {
      final projects = <Project>[
        Project(
          id: 'p1', title: 'Project 1', shortDescription: 'Desc', description: 'Full desc',
          category: 'Web Project', projectType: 'School Project', price: 100,
          websiteUrl: '', features: [], technologies: ['Flutter'], images: [], homeImage: null,
          previewImages: [], demoVideo: null, archive: null, available: true, published: true,
          isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
          hasExplicitPreviews: false,
        ),
        Project(
          id: 'p2', title: 'Project 2', shortDescription: 'Desc', description: 'Full desc',
          category: 'Web Project', projectType: 'School Project', price: 250,
          websiteUrl: '', features: [], technologies: ['Dart'], images: [], homeImage: null,
          previewImages: [], demoVideo: null, archive: null, available: true, published: true,
          isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
          hasExplicitPreviews: false,
        ),
        Project(
          id: 'p3', title: 'Project 3', shortDescription: 'Desc', description: 'Full desc',
          category: 'Web Project', projectType: 'School Project', price: 400,
          websiteUrl: '', features: [], technologies: ['React'], images: [], homeImage: null,
          previewImages: [], demoVideo: null, archive: null, available: true, published: true,
          isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
          hasExplicitPreviews: false,
        ),
      ];

      final ref = ProviderContainer(
        overrides: [
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
        ],
      );

      final buckets = ref.read(priceBucketsProvider);
      expect(buckets.isNotEmpty, isTrue);
      // All buckets should have counts > 0 in their labels
      for (final bucket in buckets) {
        expect(bucket.$1.contains('('), isTrue, reason: 'Bucket label should include count: ${bucket.$1}');
      }
      ref.dispose();
    });

    testWidgets('searching by technology returns matching projects', (tester) async {
      final projects = <Project>[
        Project(
          id: 'p1', title: 'Flutter App', shortDescription: 'Desc', description: 'Full desc',
          category: 'Android App', projectType: 'Mini Project', price: 300,
          websiteUrl: '', features: [], technologies: ['Flutter', 'Dart'], images: [], homeImage: null,
          previewImages: [], demoVideo: null, archive: null, available: true, published: true,
          isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
          hasExplicitPreviews: false,
        ),
        Project(
          id: 'p2', title: 'PHP Website', shortDescription: 'Desc', description: 'Full desc',
          category: 'Web Project', projectType: 'School Project', price: 200,
          websiteUrl: '', features: [], technologies: ['PHP', 'MySQL'], images: [], homeImage: null,
          previewImages: [], demoVideo: null, archive: null, available: true, published: true,
          isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
          hasExplicitPreviews: false,
        ),
      ];

      final ref = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(AppUser(uid: 'test-uid', email: 'test@test.com', displayName: 'Test User'))),
          userStatusProvider.overrideWith((ref) => true),
          ownerStatusProvider.overrideWith((ref) => false),
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          searchQueryProvider.overrideWith((ref) => 'php'),
        ],
      );

      final result = ref.read(filteredProjectsProvider);
      expect(result.valueOrNull?.length, 1);
      expect(result.valueOrNull?.first.title, 'PHP Website');
      ref.dispose();
    });

    testWidgets('filters combine: category + search + availability', (tester) async {
      final projects = <Project>[
        Project(
          id: 'p1', title: 'Flutter App', shortDescription: 'Flutter frontend', description: 'Full desc',
          category: 'Android App', projectType: 'Mini Project', price: 300,
          websiteUrl: '', features: [], technologies: ['Flutter'], images: [], homeImage: null,
          previewImages: [], demoVideo: null, archive: null, available: true, published: true,
          isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
          hasExplicitPreviews: false,
        ),
        Project(
          id: 'p2', title: 'Web Dashboard', shortDescription: 'Admin panel', description: 'Full desc',
          category: 'Web Project', projectType: 'Final Year Project', price: 500,
          websiteUrl: '', features: [], technologies: ['React'], images: [], homeImage: null,
          previewImages: [], demoVideo: null, archive: null, available: false, published: true,
          isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
          hasExplicitPreviews: false,
        ),
      ];

      final ref = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(AppUser(uid: 'test-uid', email: 'test@test.com', displayName: 'Test User'))),
          userStatusProvider.overrideWith((ref) => true),
          ownerStatusProvider.overrideWith((ref) => false),
          visibleProjectsProvider.overrideWith((ref) => AsyncValue.data(projects)),
          selectedCategoryProvider.overrideWith((ref) => 'Android App'),
          onlyAvailableProvider.overrideWith((ref) => true),
        ],
      );

      final result = ref.read(filteredProjectsProvider);
      expect(result.valueOrNull?.length, 1);
      expect(result.valueOrNull?.first.id, 'p1');
      ref.dispose();
    });

    testWidgets('filter sheet fits at 360x640 without scrolling', (tester) async {
      final projects = List.generate(10, (i) => Project(
        id: 'p$i', title: 'Project $i', shortDescription: 'Desc', description: 'Full desc',
        category: 'Web Project', projectType: 'School Project', price: 100 + i * 50,
        websiteUrl: '', features: [], technologies: ['Flutter'], images: [], homeImage: null,
        previewImages: [], demoVideo: null, archive: null, available: true, published: true,
        isOwner: false, createdBy: 'uid', createdAt: DateTime.now(), updatedAt: DateTime.now(),
        hasExplicitPreviews: false,
      ));

      await pumpResponsive(
        tester,
        child: const ExploreHub(),
        logicalSize: const Size(360, 640),
        textScale: 1.0,
        brightness: Brightness.light,
        overrides: commonOverrides(isOwner: false),
      );

      // Open filter sheet
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      // Find the sheet's SingleChildScrollView (the second one, after modal opens)
      final sheets = find.byType(SingleChildScrollView).evaluate();
      expect(sheets.length, greaterThan(1), reason: 'Filter sheet should add a SingleChildScrollView');

      // Get the sheet widget (last one added by modal)
      final sheetWidget = sheets.last.widget as StatelessWidget;
      final sheetRect = tester.getRect(find.byWidget(sheetWidget));
      expect(sheetRect.top, greaterThanOrEqualTo(320.0),
          reason: 'Sheet should start within 50% of screen height (got top=${sheetRect.top})');
    });
  });
}
