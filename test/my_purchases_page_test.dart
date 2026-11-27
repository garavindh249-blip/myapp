// Widget tests for the My Purchases screen.
//
// These pin the student-visible contract without a backend: the list only ever
// renders server-verified purchases, the empty state uses the exact copy the
// brief specifies, and a purchase whose project has been deleted or delisted
// still renders (with a note) instead of crashing. The provider that would
// query Firestore is overridden, and so are the local download-store providers
// the row's download action reads.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/auth/auth_controller.dart'
    show AppUser, authStateProvider;
import 'package:myapp/features/collection/models/project.dart';
import 'package:myapp/features/payments/data/download_store.dart';
import 'package:myapp/features/payments/models/purchase.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';
import 'package:myapp/features/payments/providers/purchases_providers.dart';
import 'package:myapp/features/profile/presentation/screens/my_purchases_page.dart';

/// A [DownloadStore] backed by in-memory state instead of shared_preferences.
class _FakeStore extends DownloadStore {
  final DownloadRecord? record;
  _FakeStore(this.record);

  @override
  Future<DownloadRecord?> read({
    required String uid,
    required String projectId,
  }) async => record;

  @override
  Future<void> write({
    required String uid,
    required DownloadRecord record,
  }) async {}

  @override
  Future<void> remove({required String uid, required String projectId}) async {}
}

Purchase _purchase({
  String projectId = 'p1',
  String title = 'Flutter Starter',
  int amountPaise = 49900,
  bool hasArchive = true,
  DateTime? verifiedAt,
}) {
  return Purchase(
    id: 'student-1__$projectId',
    studentUid: 'student-1',
    projectId: projectId,
    sellerUid: 'owner-1',
    chatId: 'student-1',
    status: Purchase.statusVerified,
    amountPaise: amountPaise,
    currency: 'INR',
    projectTitle: title,
    hasArchive: hasArchive,
    verifiedAt: verifiedAt ?? DateTime(2026, 5, 12),
  );
}

Project _project({String id = 'p1', String title = 'Flutter Starter'}) {
  return Project.fromMap({
    'title': title,
    'shortDescription': 'short',
    'description': 'long',
    'category': 'Web Project',
    'projectType': 'College Project',
    'price': 499,
    'websiteUrl': '',
    'features': const <String>[],
    'technologies': const <String>[],
    'images': const <dynamic>[],
    'homeImage': null,
    'archive': null,
    'previewImages': const <dynamic>[],
    'demoVideo': null,
    'available': true,
    'published': true,
    'createdBy': 'owner-1',
    'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
    'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
  }, id: id);
}

Widget _app(List<PurchasedProject> items, {DownloadRecord? record}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(
        (ref) => Stream<AppUser?>.value(AppUser(uid: 'student-1')),
      ),
      myPurchasesProvider.overrideWith((ref) async => items),
      downloadUserIdProvider.overrideWithValue('student-1'),
      downloadStoreProvider.overrideWithValue(_FakeStore(record)),
      projectFileExistsProvider.overrideWithValue((path) async => true),
    ],
    child: const MaterialApp(home: MyPurchasesPage()),
  );
}

/// Pumps a few frames. Not `pumpAndSettle`: a progress spinner can animate
/// forever, so settling would time out.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('an empty list shows the required empty state', (tester) async {
    await tester.pumpWidget(_app(const []));
    await _settle(tester);

    expect(find.text('No Purchases Yet'), findsOneWidget);
    expect(find.text('Projects you purchase will appear here.'), findsOneWidget);
    expect(find.text('Explore Projects'), findsOneWidget);
    expect(find.text('Download Project'), findsNothing);
  });

  testWidgets('a verified purchase appears with its details and a download', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([
        PurchasedProject(
          purchase: _purchase(title: 'Flutter Starter', amountPaise: 49900),
          project: _project(title: 'Flutter Starter'),
        ),
      ]),
    );
    await _settle(tester);

    expect(find.text('Flutter Starter'), findsOneWidget);
    expect(find.text('Sold by Admin'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('₹499'), findsOneWidget);
    expect(find.text('12 May 2026'), findsOneWidget);
    expect(find.text('View Project'), findsOneWidget);
    expect(find.text('Download Project'), findsOneWidget);
    expect(find.text('No Purchases Yet'), findsNothing);
  });

  testWidgets('a deleted project still renders with the stored title', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([
        PurchasedProject(
          purchase: _purchase(title: 'Deleted Project', hasArchive: true),
          project: null,
        ),
      ]),
    );
    await _settle(tester);

    // The title recorded at purchase time is the fallback.
    expect(find.text('Deleted Project'), findsOneWidget);
    expect(
      find.text('This project is no longer listed, but your purchase is saved.'),
      findsOneWidget,
    );
    // Nothing to open, so no View action; the archive is still downloadable.
    expect(find.text('View Project'), findsNothing);
    expect(find.text('Download Project'), findsOneWidget);
  });

  testWidgets('a purchase with no archive explains instead of offering a '
      'download', (tester) async {
    await tester.pumpWidget(
      _app([
        PurchasedProject(
          purchase: _purchase(hasArchive: false),
          project: _project(),
        ),
      ]),
    );
    await _settle(tester);

    expect(find.text('Download Project'), findsNothing);
    expect(
      find.text('No downloadable file is attached to this purchase yet.'),
      findsOneWidget,
    );
    // The project itself is still viewable.
    expect(find.text('View Project'), findsOneWidget);
  });

  testWidgets('an already-saved archive offers Share and Open, not Download', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        [
          PurchasedProject(purchase: _purchase(), project: _project()),
        ],
        record: DownloadRecord(
          projectId: 'p1',
          path: '/data/index.zip',
          fileName: 'index.zip',
          sizeBytes: 64,
          downloadedAt: DateTime(2026, 5, 12),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Download Project'), findsNothing);
  });
}
