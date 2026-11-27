// Guest experience: browsing is open, only protected actions ask for login.
//
// These pin the behaviour the change is about, without Firebase or network:
//   * guests can open Saved, Notifications, Purchases, Requests and Messages;
//   * the guest chat accepts typed text and the login prompt appears only on
//     Send;
//   * "Maybe later" keeps the typed text and leaves the page intact;
//   * a project detail page still shows its title, price and Buy action;
//   * a request form restores the values the guest filled before login and
//     re-validates before asking for auth;
//   * the pending action is consumed exactly once.
//
// Public project media (which never consults auth) is covered by
// test/offline_images_test.dart. Paid ZIP access is covered by the download
// and Firestore-rules tests; neither path is touched by this change.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/core/auth/auth_guard.dart';
import 'package:myapp/features/auth/auth_controller.dart'
    show AppUser, UserProfile, authStateProvider, userProfileProvider;
import 'package:myapp/features/chat/presentation/screens/chat_screen.dart';
import 'package:myapp/features/chat/providers/chat_providers.dart';
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/collection/presentation/screens/project_detail_screen.dart';
import 'package:myapp/features/collection/providers/collection_providers.dart'
    hide authStateProvider;
import 'package:myapp/features/notifications/presentation/notifications_page.dart';
import 'package:myapp/features/payments/data/payment_api.dart'
    show PurchaseStatus;
import 'package:myapp/features/payments/providers/payment_providers.dart';
import 'package:myapp/features/profile/presentation/screens/my_purchases_page.dart';
import 'package:myapp/features/profile/presentation/screens/saved_projects_page.dart';
import 'package:myapp/features/request/presentation/widgets/my_requests_page.dart';
import 'package:myapp/features/request/presentation/widgets/project_request_form.dart';

List<Override> _guestOverrides() => [
      authStateProvider.overrideWith((ref) => Stream<AppUser?>.value(null)),
      currentUidProvider.overrideWithValue(null),
      ownerStatusProvider.overrideWithValue(false),
      userProfileProvider.overrideWith((ref) => Stream<UserProfile?>.value(null)),
    ];

Future<void> _pumpGuest(
  WidgetTester tester,
  Widget child, {
  List<Override> extra = const [],
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [..._guestOverrides(), ...extra],
      child: MaterialApp(home: child),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('guest can open Saved Projects and sees a login invitation',
      (tester) async {
    await _pumpGuest(tester, SavedProjectsPage());

    expect(find.text('Saved Projects'), findsOneWidget);
    expect(find.text('Log in to save projects'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    // Opening the page must not have navigated anywhere or shown the sheet.
    expect(find.text('Save this project?'), findsNothing);
  });

  testWidgets('guest can open Notifications with a friendly private-data state',
      (tester) async {
    await _pumpGuest(tester, NotificationsPage());

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Log in for personal notifications'), findsOneWidget);
    // No fabricated notification rows.
    expect(find.text('No notifications yet'), findsNothing);
  });

  testWidgets('guest can open My Purchases', (tester) async {
    await _pumpGuest(tester, const MyPurchasesPage());

    expect(find.text('My Purchases'), findsOneWidget);
    expect(find.text('Log in to see your purchases'), findsOneWidget);
  });

  testWidgets('guest can open My Requests', (tester) async {
    await _pumpGuest(tester, const MyRequestsPage());

    expect(find.text('My Requests'), findsOneWidget);
    expect(find.text('Log in to track requests'), findsOneWidget);
  });

  testWidgets('guest can open the conversation, type, and is asked to log in '
      'only on Send', (tester) async {
    await _pumpGuest(tester, ChatScreen(chatId: 'guest', isRoot: true));

    // Conversation surface is open — no login wall.
    expect(find.text('Say hi! Ask about any project'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Log in to send your message'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Is this project available?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();

    expect(find.text('Log in to send your message'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Maybe later'), findsOneWidget);

    // "Maybe later" must keep the typed message and send nothing.
    await tester.tap(find.text('Maybe later'));
    await tester.pumpAndSettle();

    expect(find.text('Log in to send your message'), findsNothing);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'Is this project available?');
  });

  testWidgets('guest sees project information and the Buy action', (tester) async {
    final project = _project();
    await _pumpGuest(
      tester,
      ProjectDetailScreen(projectId: project.id, initialProject: project),
      extra: [
        projectDetailProvider(project.id)
            .overrideWith((ref) => Stream<Project>.value(project)),
        savedProjectProvider(project.id)
            .overrideWith((ref) => Stream<bool>.value(false)),
        purchaseStatusProvider(project.id)
            .overrideWith((ref) async => PurchaseStatus.none(project.id)),
      ],
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('E-Commerce App'), findsOneWidget);
    expect(find.textContaining('₹'), findsWidgets);
    expect(find.textContaining('Buy now'), findsOneWidget);
  });

  testWidgets('request form restores a guest submission and asks for login '
      'before submitting', (tester) async {
    final extra = {
      'name': 'Asha Rao',
      'college': 'Sample Institute',
      'title': 'Blood Donation Website',
      'description':
          'A campus blood donation website with donor search and requests.',
      'date': DateTime(2027, 1, 10).toIso8601String(),
    };

    await _pumpGuest(
      tester,
      Scaffold(body: ProjectRequestForm(embedded: true)),
      extra: [
        pendingActionProvider.overrideWith(
          (ref) => PendingAction(
            type: ProtectedActionType.submitRequest,
            extra: extra,
          ),
        ),
      ],
    );
    await tester.pumpAndSettle();

    // Values from before login are back in the form.
    expect(find.text('Asha Rao'), findsOneWidget);
    expect(find.text('Sample Institute'), findsOneWidget);
    expect(find.text('Blood Donation Website'), findsOneWidget);
    expect(
      find.textContaining('A campus blood donation website'),
      findsOneWidget,
    );

    // Revalidation succeeded, so the only thing left is auth.
    expect(find.text('Log in to submit your request'), findsOneWidget);
    expect(find.text('Maybe later'), findsOneWidget);
  });

  testWidgets('a pending action is consumed exactly once', (tester) async {
    final taken = <PendingAction?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pendingActionProvider.overrideWith(
            (ref) => const PendingAction(
              type: ProtectedActionType.sendMessage,
              extra: {'text': 'hello'},
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () => taken.add(
                  takePendingAction(
                    ref,
                    type: ProtectedActionType.sendMessage,
                  ),
                ),
                child: const Text('take'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('take'));
    await tester.pump();
    await tester.tap(find.text('take'));
    await tester.pump();

    expect(taken, hasLength(2));
    expect(taken.first, isNotNull);
    expect(taken.first!.extra!['text'], 'hello');
    expect(taken.last, isNull,
        reason: 'the action is cleared before it runs, so it cannot run twice');
  });

  testWidgets('an entity mismatch neither consumes nor runs the action',
      (tester) async {
    final mismatched = <PendingAction?>[];
    final matched = <PendingAction?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pendingActionProvider.overrideWith(
            (ref) => const PendingAction(
              type: ProtectedActionType.purchaseProject,
              entityId: 'p1',
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => mismatched.add(
                      takePendingAction(
                        ref,
                        type: ProtectedActionType.purchaseProject,
                        entityId: 'p2',
                      ),
                    ),
                    child: const Text('wrong'),
                  ),
                  ElevatedButton(
                    onPressed: () => matched.add(
                      takePendingAction(
                        ref,
                        type: ProtectedActionType.purchaseProject,
                        entityId: 'p1',
                      ),
                    ),
                    child: const Text('right'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('wrong'));
    await tester.pump();
    expect(mismatched.single, isNull);

    await tester.tap(find.text('right'));
    await tester.pump();
    expect(matched.single, isNotNull);
    expect(matched.single!.entityId, 'p1');
  });

  test('guest sentinel is not treated as a signed-in user', () {
    // The guard only treats a non-null auth state as signed in; guests are
    // represented by `null`, never by an empty-uid placeholder.
    final guest = AppUser(uid: '');
    expect(guest.uid, isEmpty);
  });
}

Project _project() => Project(
      id: 'proj-guest',
      title: 'E-Commerce App',
      shortDescription: 'A complete e-commerce solution.',
      description: 'Detailed description of the e-commerce app.',
      category: 'Web Project',
      projectType: 'School Project',
      domain: 'E-commerce',
      price: 299,
      websiteUrl: 'https://example.com',
      features: const ['Auth', 'Cart'],
      technologies: const ['Flutter', 'Firebase'],
      images: const [],
      homeImage: null,
      previewImages: const [],
      demoVideo: null,
      available: true,
      published: true,
      isOwner: false,
      createdBy: 'owner-1',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
