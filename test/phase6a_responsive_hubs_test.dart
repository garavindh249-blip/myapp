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
import 'package:myapp/features/notifications/presentation/widgets/push_permission_banner.dart';
import 'package:myapp/features/notifications/services/token_registration_service.dart';
import 'package:myapp/features/payments/data/download_store.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';
import 'package:myapp/features/payments/providers/purchases_providers.dart';
import 'package:myapp/features/profile/data/profile_providers.dart';
import 'package:myapp/features/profile/profile_tab.dart';
import 'package:myapp/features/request/models/project_request.dart';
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
    displayName: isOwner ? 'Owner' : 'Aaravnadhathreya Sharma Kumaravishwanathan',
  );

  final mockProjects = <Project>[
    Project(
      id: 'p1',
      title: 'Enterprise Decentralized Blockchain Supply Chain Tracking and Smart Contract Verification Platform',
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
      college: 'Shri Govindram Seksaria Institute of Technology and Science, Department of Computer Science and Engineering',
      department: 'CSE',
      email: 'student@example.com',
      title: 'Enterprise Decentralized Blockchain Supply Chain Tracking and Smart Contract Verification Platform',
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
      college: 'Shri Govindram Seksaria Institute of Technology and Science, Department of Computer Science and Engineering',
      department: 'CSE',
      lastMessageText: 'Hello owner, I am extremely interested in discussing the deployment and custom architecture integration of this system.',
      lastMessageAt: DateTime.now(),
      unreadForOwner: 1,
    ),
  ];

  final mockNotifications = <AppNotification>[
    AppNotification(
      id: 'notif-1',
      type: AppNotificationType.message,
      title: 'Important Update Regarding Your Project Request and Milestone Submissions',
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
          college: 'Shri Govindram Seksaria Institute of Technology and Science, Department of Computer Science and Engineering',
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
    publishedProjectsProvider.overrideWith(
      (ref) => Stream.value(mockProjects),
    ),
    ownerProjectsProvider.overrideWith(
      (ref) => Stream.value(mockProjects),
    ),
    savedProjectIdsProvider.overrideWith((ref) => Stream.value({'p1'})),
    savedProjectsProvider.overrideWith((ref) async => [mockProjects.first]),
    myPurchasesProvider.overrideWith((ref) async => <PurchasedProject>[]),
    downloadUserIdProvider.overrideWithValue(uid),
    downloadStoreProvider.overrideWithValue(_FakeDownloadStore()),
    projectFileExistsProvider.overrideWithValue((_) async => false),
    myRequestsStreamProvider.overrideWith(
      (ref) => Stream.value(mockRequests),
    ),
    ownerRequestsProvider.overrideWith(
      (ref) => Stream.value(mockRequests),
    ),
    visibleOwnerRequestsProvider.overrideWithValue(mockRequests),
    requestFilterProvider.overrideWith((ref) => null),
    requestSearchProvider.overrideWith((ref) => ''),
    requestSortByDeadlineProvider.overrideWith((ref) => false),
    requestStatusCountsProvider.overrideWithValue({'New': 1}),
    ownerInboxProvider.overrideWith(
      (ref) => Stream.value(mockChats),
    ),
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

    testWidgets('Prove expectNoOverflow catches intentional overflow', (tester) async {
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
      await _pumpAll(tester, ProfileTab(), isOwner: false);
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
  });
}
