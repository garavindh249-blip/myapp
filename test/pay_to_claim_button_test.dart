// Widget tests for the ownership-aware purchase action.
//
// These pin the behaviour that matters for the "repeated Buy / already-paid"
// requirement WITHOUT a backend: the action consults the server-side purchase
// status, so an already-owned project offers Download (or Share/Open once saved)
// instead of asking the student to pay again. The purchase status, the local
// download store and the file-existence check are all overridden, so no
// Firebase, network or real filesystem is touched.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/payments/data/download_store.dart';
import 'package:myapp/features/payments/data/payment_api.dart';
import 'package:myapp/features/payments/presentation/pay_to_claim_button.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';

/// A [DownloadStore] backed by an in-memory record instead of shared_preferences.
class _FakeStore extends DownloadStore {
  final DownloadRecord? record;

  _FakeStore(this.record);

  @override
  Future<DownloadRecord?> read({
    required String uid,
    required String projectId,
  }) async {
    return record;
  }

  @override
  Future<void> write({
    required String uid,
    required DownloadRecord record,
  }) async {}

  @override
  Future<void> remove({required String uid, required String projectId}) async {}
}

const _verified = PurchaseStatus(
  status: 'verified',
  verified: true,
  projectId: 'p1',
);

DownloadRecord _record({String path = '/data/index.zip'}) => DownloadRecord(
  projectId: 'p1',
  path: path,
  fileName: 'index.zip',
  sizeBytes: 64,
  downloadedAt: DateTime(2026, 5, 1),
);

Widget _app(List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: const MaterialApp(
      home: Scaffold(
        body: PayToClaimButton(projectId: 'p1', projectTitle: 'Demo Project'),
      ),
    ),
  );
}

/// Common overrides: signed in, and the given store/file-existence answers.
List<Override> _base({
  required PurchaseStatus status,
  required DownloadRecord? record,
  bool fileExists = true,
}) {
  return [
    purchaseStatusProvider('p1').overrideWith((ref) async => status),
    downloadUserIdProvider.overrideWithValue('student-1'),
    downloadStoreProvider.overrideWithValue(_FakeStore(record)),
    projectFileExistsProvider.overrideWithValue((path) async => fileExists),
  ];
}

/// Pumps a few frames. Not `pumpAndSettle`: the checking spinner animates
/// forever, so settling would time out.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('not-owned project offers Buy now', (tester) async {
    await tester.pumpWidget(
      _app(_base(status: const PurchaseStatus.none('p1'), record: null)),
    );
    await _settle(tester);

    expect(find.textContaining('Buy now'), findsOneWidget);
    expect(find.text('Download Project'), findsNothing);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('already-owned project offers Download instead of Buy now', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_base(status: _verified, record: null)));
    await _settle(tester);

    expect(find.text('Download Project'), findsOneWidget);
    expect(find.textContaining('Buy now'), findsNothing);
  });

  testWidgets('already-downloaded project offers Share and Open', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_base(status: _verified, record: _record())));
    await _settle(tester);

    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Download Project'), findsNothing);
    expect(find.textContaining('Buy now'), findsNothing);
  });

  testWidgets('a record whose file is gone falls back to Download', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_base(status: _verified, record: _record(), fileExists: false)),
    );
    await _settle(tester);

    expect(find.text('Download Project'), findsOneWidget);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('a paid project never flashes the Buy now button first', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_base(status: _verified, record: _record())));
    // The very first frame, before the status resolves, must not be the pay
    // action (the whole point of the "already paid" fix).
    expect(find.textContaining('Buy now'), findsNothing);

    await _settle(tester);
    expect(find.textContaining('Buy now'), findsNothing);
    expect(find.text('Share'), findsOneWidget);
  });

  // -----------------------------------------------------------------------
  // Blink highlight tests
  // -----------------------------------------------------------------------

  testWidgets('highlightToken 0 shows no blink decoration', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _base(status: const PurchaseStatus.none('p1'), record: null),
        child: const MaterialApp(
          home: Scaffold(
            body: PayToClaimButton(
              projectId: 'p1',
              projectTitle: 'Demo Project',
              highlightToken: 0,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    // No DecoratedBox with a border should exist when token is 0.
    final decorated = tester.widgetList<DecoratedBox>(find.byType(DecoratedBox));
    final hasBorder = decorated.any((d) {
      final deco = d.decoration as BoxDecoration?;
      return deco?.border != null;
    });
    expect(hasBorder, isFalse);
  });

  testWidgets('increasing highlightToken starts exactly one blink run', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _base(status: const PurchaseStatus.none('p1'), record: null),
        child: const MaterialApp(
          home: Scaffold(
            body: PayToClaimButton(
              projectId: 'p1',
              projectTitle: 'Demo Project',
              highlightToken: 0,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    // Rebuild with token 1 — this is the "Buy action" signal.
    await tester.pumpWidget(
      ProviderScope(
        overrides: _base(status: const PurchaseStatus.none('p1'), record: null),
        child: const MaterialApp(
          home: Scaffold(
            body: PayToClaimButton(
              projectId: 'p1',
              projectTitle: 'Demo Project',
              highlightToken: 1,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final dynamic state = tester.state(find.byType(PayToClaimButton));
    expect(state.blinkRunCount, 1);
  });

  testWidgets('same highlightToken on rebuild does NOT restart the blink', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _base(status: const PurchaseStatus.none('p1'), record: null),
        child: const MaterialApp(
          home: Scaffold(
            body: PayToClaimButton(
              projectId: 'p1',
              projectTitle: 'Demo Project',
              highlightToken: 1,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    final dynamic state = tester.state(find.byType(PayToClaimButton));
    expect(state.blinkRunCount, 1);

    // Rebuild with the SAME token — simulates a Firestore stream update.
    await tester.pumpWidget(
      ProviderScope(
        overrides: _base(status: const PurchaseStatus.none('p1'), record: null),
        child: const MaterialApp(
          home: Scaffold(
            body: PayToClaimButton(
              projectId: 'p1',
              projectTitle: 'Demo Project',
              highlightToken: 1,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Still 1 — the blink was NOT restarted.
    expect(state.blinkRunCount, 1);
  });

  testWidgets('blink animation completes and returns to normal appearance', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _base(status: const PurchaseStatus.none('p1'), record: null),
        child: const MaterialApp(
          home: Scaffold(
            body: PayToClaimButton(
              projectId: 'p1',
              projectTitle: 'Demo Project',
              highlightToken: 1,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Pump through the full 880ms animation.
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump(const Duration(milliseconds: 100));

    // After completion, no DecoratedBox with a border should remain.
    final decorated = tester.widgetList<DecoratedBox>(find.byType(DecoratedBox));
    final hasBorder = decorated.any((d) {
      final deco = d.decoration as BoxDecoration?;
      return deco?.border != null;
    });
    expect(hasBorder, isFalse);
  });

  testWidgets('blink produces exactly two highlight peaks', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _base(status: const PurchaseStatus.none('p1'), record: null),
        child: const MaterialApp(
          home: Scaffold(
            body: PayToClaimButton(
              projectId: 'p1',
              projectTitle: 'Demo Project',
              highlightToken: 1,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Sample the border alpha at fine intervals and count peaks.
    // The sequence is: up(0→1), down(1→0), up(0→1), down(1→0).
    // We expect exactly 2 times where alpha crosses 0.5 going up.
    var peakCount = 0;
    var previousAlpha = 0.0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      final decorated = tester.widgetList<DecoratedBox>(
        find.byType(DecoratedBox),
      );
      var alpha = 0.0;
      for (final d in decorated) {
        final deco = d.decoration as BoxDecoration?;
        final border = deco?.border;
        if (border != null) {
          final a = border.top.color.a;
          if (a > alpha) alpha = a;
        }
      }
      if (previousAlpha < 0.5 && alpha >= 0.5) peakCount++;
      previousAlpha = alpha;
    }

    expect(peakCount, 2, reason: 'exactly two blink cycles');
  });
}
