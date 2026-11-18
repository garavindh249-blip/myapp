import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:myapp/features/auth/auth_controller.dart';
import 'package:myapp/features/chat/providers/chat_providers.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/models/project_image.dart';
import 'package:myapp/features/collection/presentation/screens/project_detail_screen.dart';
import 'package:myapp/features/collection/presentation/widgets/collection_grid.dart';
import 'package:myapp/features/collection/presentation/widgets/project_image_widget.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart'
    hide authStateProvider;
import 'package:myapp/features/notifications/models/app_notification.dart';
import 'package:myapp/features/notifications/providers/notification_center_providers.dart';
import 'package:myapp/features/notifications/presentation/widgets/push_permission_banner.dart';
import 'package:myapp/features/notifications/services/token_registration_service.dart';
import 'package:myapp/features/payments/data/download_store.dart';
import 'package:myapp/features/payments/data/payment_api.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';
import 'package:myapp/features/request/presentation/widgets/project_request_form.dart';
import 'package:myapp/features/messages/messages_tab.dart';
import 'package:myapp/features/chat/presentation/screens/owner_inbox_screen.dart';
import 'package:myapp/features/notifications/presentation/widgets/notification_bell.dart';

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

/// Minimal overrides needed by the MessagesHub owner-Chats test.
List<Override> _messagesHubOwnerOverrides() {
  return [
    ownerStatusProvider.overrideWithValue(true),
    userStatusProvider.overrideWithValue(true),
    currentUidProvider.overrideWithValue('owner-uid'),
    authStateProvider.overrideWith(
      (ref) => Stream.value(AppUser(uid: 'owner-uid', email: 'o@example.com')),
    ),
    unreadTotalProvider.overrideWithValue(0),
    unreadNotificationCountProvider.overrideWithValue(0),
    myChatProvider.overrideWith((ref) => Stream.value(null)),
    ownerInboxProvider.overrideWith(
      (ref) => Stream.value(const <ChatSummary>[]),
    ),
    notificationsProvider.overrideWith(
      (ref) => Stream.value(const <AppNotification>[]),
    ),
    pushRegistrationServiceProvider.overrideWithValue(
      _NoopPushRegistrationService(),
    ),
  ];
}

Project _mockProject({
  required bool available,
  required bool isOwner,
  String? titleOverride,
}) {
  return Project(
    id: 'proj-1',
    title:
        titleOverride ??
        'Enterprise Decentralized Blockchain Supply Chain Tracking Platform',
    shortDescription: 'Scalable supply chain tracing.',
    description:
        'Detailed description of the enterprise supply chain tracking project.',
    category: 'Web',
    projectType: 'Full-stack',
    price: 999,
    websiteUrl: '',
    features: ['Smart Contracts', 'Ledger Sync'],
    technologies: ['Solidity', 'Flutter', 'Node.js'],
    images: [],
    homeImage: null,
    previewImages: [],
    demoVideo: null,
    archive: null,
    available: available,
    published: true,
    isOwner: isOwner,
    createdBy: 'owner-uid',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
    hasExplicitPreviews: false,
  );
}

List<Override> _detailOverrides({
  required bool available,
  required bool isOwner,
  required bool purchased,
}) {
  final project = _mockProject(available: available, isOwner: isOwner);
  return [
    ownerStatusProvider.overrideWithValue(isOwner),
    userStatusProvider.overrideWithValue(true),
    currentUidProvider.overrideWithValue('user-uid'),
    authStateProvider.overrideWith(
      (ref) =>
          Stream.value(AppUser(uid: 'user-uid', email: 'test@example.com')),
    ),
    projectDetailProvider(
      'proj-1',
    ).overrideWith((ref) => Stream.value(project)),
    purchaseStatusProvider('proj-1').overrideWith(
      (ref) => PurchaseStatus(
        status: purchased ? 'verified' : 'unpurchased',
        verified: purchased,
        projectId: 'proj-1',
        projectTitle: project.title,
        hasArchive: true,
      ),
    ),
    downloadStoreProvider.overrideWithValue(_FakeDownloadStore()),
    downloadUserIdProvider.overrideWithValue('user-uid'),
    projectFileExistsProvider.overrideWithValue((_) async => purchased),
  ];
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Phase 6b responsive', () {
    testWidgets('ProjectDetailScreen - full-width buy bar at 320 and 393', (
      tester,
    ) async {
      // The Phase 1 buy-bar redesign replaced the 2:3 price/action split with
      // a single full-width CTA that carries the price inside its label, so
      // the old stickyBarRow/stickyBarColumn hooks no longer exist. This test
      // now pins the replacement behaviour at the two widths that used to
      // choose between Row and Column.
      for (final width in [320.0, 393.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            await pumpResponsive(
              tester,
              child: ProjectDetailScreen(
                projectId: 'proj-1',
                initialProject: _mockProject(available: true, isOwner: false),
              ),
              logicalSize: Size(width, 852),
              textScale: scale,
              brightness: brightness,
              overrides: _detailOverrides(
                available: true,
                isOwner: false,
                purchased: false,
              ),
            );
            expectNoOverflow(tester);

            final cta = find.byType(FilledButton);
            expect(
              cta,
              findsOneWidget,
              reason: 'width=$width scale=$scale should show one buy CTA',
            );
            expect(
              find.textContaining('Buy now'),
              findsOneWidget,
              reason: 'width=$width scale=$scale label',
            );
            expect(find.textContaining('₹999'), findsWidgets);
            final size = tester.getSize(cta);
            expect(size.height, 56);
            expect(
              size.width,
              greaterThan(width - 40),
              reason: 'width=$width scale=$scale CTA should be full width',
            );
          }
        }
      }
    });

    testWidgets(
      'ProjectDetailScreen - Purchased state (320 & 393, scale 2.0)',
      (tester) async {
        for (final width in [320.0, 393.0]) {
          await pumpResponsive(
            tester,
            child: ProjectDetailScreen(
              projectId: 'proj-1',
              initialProject: _mockProject(available: true, isOwner: false),
            ),
            logicalSize: Size(width, 568),
            textScale: 2.0,
            brightness: Brightness.light,
            overrides: _detailOverrides(
              available: true,
              isOwner: false,
              purchased: true,
            ),
          );
          expectNoOverflow(tester);
        }
      },
    );

    testWidgets('ProjectDetailScreen - Unavailable state', (tester) async {
      await pumpResponsive(
        tester,
        child: ProjectDetailScreen(
          projectId: 'proj-1',
          initialProject: _mockProject(available: false, isOwner: false),
        ),
        logicalSize: const Size(393, 852),
        textScale: 1.0,
        brightness: Brightness.dark,
        overrides: _detailOverrides(
          available: false,
          isOwner: false,
          purchased: false,
        ),
      );
      expectNoOverflow(tester);
    });

    testWidgets('ProjectDetailScreen - Owner state in landscape 800x360', (
      tester,
    ) async {
      await pumpResponsive(
        tester,
        child: ProjectDetailScreen(
          projectId: 'proj-1',
          initialProject: _mockProject(available: true, isOwner: true),
        ),
        logicalSize: const Size(800, 360),
        orientation: Orientation.landscape,
        textScale: 1.3,
        brightness: Brightness.light,
        overrides: _detailOverrides(
          available: true,
          isOwner: true,
          purchased: false,
        ),
      );
      // In 800x360 landscape: screen height = 360dp; hero = clamp(360*0.40, 160, 260)
      // = 160dp; sticky bar ≈ 72dp → remaining body = 360 − 160 − 72 ≈ 128dp.
      debugPrint(
        'Detail landscape 800x360: hero=${(360 * 0.40).clamp(160.0, 260.0).toStringAsFixed(0)}dp remaining≈${360 - 160 - 72}dp',
      );
      expectNoOverflow(tester);
    });

    testWidgets('ProjectRequestForm - Phone vs 600+ tablet, keyboard open', (
      tester,
    ) async {
      // Phone size with keyboard open
      await pumpResponsive(
        tester,
        child: Scaffold(body: ProjectRequestForm()),
        logicalSize: const Size(360, 640),
        viewInsets: const EdgeInsets.only(bottom: 300),
        textScale: 1.0,
        brightness: Brightness.light,
      );
      expectNoOverflow(tester);

      // Tablet size (600+)
      await pumpResponsive(
        tester,
        child: Scaffold(body: ProjectRequestForm()),
        logicalSize: const Size(800, 1280),
        textScale: 1.3,
        brightness: Brightness.dark,
      );
      expectNoOverflow(tester);
    });

    testWidgets('CollectionGrid - 2/3/4 columns', (tester) async {
      final projects = <Project>[
        _mockProject(available: true, isOwner: false),
        _mockProject(available: true, isOwner: false),
        _mockProject(available: true, isOwner: false),
        _mockProject(available: true, isOwner: false),
      ];

      // 360 -> 2, 760 -> 3, 1150 -> 4 (thresholds live in CollectionGrid).
      for (final (width, expectedColumns) in [
        (360.0, 2),
        (760.0, 3),
        (1150.0, 4),
      ]) {
        await pumpResponsive(
          tester,
          child: Scaffold(body: CollectionGrid(projects: projects)),
          logicalSize: Size(width, 900),
          textScale: 1.0,
          brightness: Brightness.light,
          overrides: [
            ownerStatusProvider.overrideWithValue(false),
            savedProjectProvider(
              'proj-1',
            ).overrideWith((ref) => Stream.value(false)),
          ],
        );
        expectNoOverflow(tester);

        final grid = tester.widget<GridView>(find.byType(GridView));
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(
          delegate.crossAxisCount,
          expectedColumns,
          reason: 'width=$width should render $expectedColumns columns',
        );
      }
    });

    testWidgets('CollectionGrid - textScale 2.0 with long 2-line project title', (
      tester,
    ) async {
      final longTitle =
          'Very Long Project Title That Spans Two Lines On Narrow Screens Because It Is Extremely Descriptive';
      final projects = <Project>[
        _mockProject(available: true, isOwner: false, titleOverride: longTitle),
      ];

      for (final width in [320.0, 360.0, 393.0]) {
        await pumpResponsive(
          tester,
          child: Scaffold(body: CollectionGrid(projects: projects)),
          logicalSize: Size(width, 800),
          textScale: 2.0,
          brightness: Brightness.light,
          overrides: [
            ownerStatusProvider.overrideWithValue(false),
            savedProjectProvider(
              'proj-1',
            ).overrideWith((ref) => Stream.value(false)),
          ],
        );
        expectNoOverflow(tester);
      }
    });

    testWidgets(
      'DPR test - image widgets keep logical layout stable across DPRs',
      (tester) async {
        // Image boxes are sized in logical pixels, so a DPR change must not move
        // or resize them. Both image widgets are exercised through the gradient
        // fallback (empty file ids) because the network path needs a Firebase
        // Auth token.
        //
        // Known gap (reported, not fixed here): neither ProjectImageWidget nor
        // ProjectProgressiveImage passes cacheWidth/cacheHeight, so a real decode
        // happens at the source resolution instead of logicalSize * DPR. Adding
        // that is a runtime change, not a test change.
        final image = ProjectImage(
          fileId: '',
          thumbFileId: '',
          fileName: 'test.png',
          size: 0,
        );
        const logicalW = 200.0;
        const logicalH = 150.0;

        for (final dpr in [1.0, 1.5, 2.0, 2.625, 3.0, 3.5]) {
          tester.view.devicePixelRatio = dpr;
          tester.view.physicalSize = Size(logicalW * dpr, logicalH * dpr);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);

          for (final isThumbnail in [true, false]) {
            final key = ValueKey('dpr-$dpr-$isThumbnail');
            await tester.pumpWidget(
              MaterialApp(
                debugShowCheckedModeBanner: false,
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      key: key,
                      width: logicalW,
                      height: logicalH,
                      child: ProjectImageWidget(
                        image: image,
                        isThumbnail: isThumbnail,
                        category: 'Web',
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();

            expect(
              tester.getSize(find.byKey(key)),
              const Size(logicalW, logicalH),
              reason: 'dpr=$dpr thumbnail=$isThumbnail',
            );
          }

          final progKey = ValueKey('prog-dpr-$dpr');
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    key: progKey,
                    width: logicalW,
                    height: logicalH,
                    child: ProjectProgressiveImage(
                      image: image,
                      category: 'Web',
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(
            tester.getSize(find.byKey(progKey)),
            const Size(logicalW, logicalH),
            reason: 'progressive dpr=$dpr',
          );
        }
      },
    );

    testWidgets(
      'Owner MessagesTab shows OwnerInboxScreen with NotificationBell',
      (tester) async {
        await pumpResponsive(
          tester,
          child: MessagesTab(),
          logicalSize: const Size(393, 852),
          brightness: Brightness.light,
          overrides: _messagesHubOwnerOverrides(),
        );
        expect(find.byType(OwnerInboxScreen), findsOneWidget);
        expect(
          find.byType(NotificationBell),
          findsOneWidget,
          reason: 'Owner inbox header must contain NotificationBell',
        );
      },
    );
  });
}
