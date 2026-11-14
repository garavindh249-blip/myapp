// Regression test for the post-download confirmation snack bar.
//
// WHY THIS EXISTS: this Flutter SDK's [SnackBar] defaults `persist` to
// `action != null`, so an action-bearing snack bar (ours carries "Share") stays
// on screen INDEFINITELY unless `persist` is set explicitly. That was observed
// on the Android emulator: the "Saved as index.zip (19.7 MB)" confirmation was
// still visible more than twelve seconds after the download, instead of the
// required ~five seconds. The success snack bar must therefore opt out with
// `persist: false`, and this test pins both the configuration and the resulting
// auto-dismiss behaviour.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/payments/presentation/purchase_success_dialog.dart';

void main() {
  test('the saved confirmation auto-dismisses (persist is explicitly false)', () {
    final snackBar = buildDownloadSavedSnackBar(
      message: 'Saved as index.zip (19.7 MB)',
      onShare: () {},
    );

    expect(snackBar.duration, const Duration(seconds: 5));
    // The trap: without this the SDK keeps action snack bars up forever.
    expect(snackBar.persist, isFalse);
    expect(snackBar.action, isNotNull);
  });

  testWidgets('the saved confirmation disappears after about five seconds', (
    tester,
  ) async {
    final messengerKey = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: messengerKey,
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    );

    messengerKey.currentState!.showSnackBar(
      buildDownloadSavedSnackBar(
        message: 'Saved as index.zip (19.7 MB)',
        onShare: () {},
      ),
    );

    // Run the entrance animation and confirm it is up, with a usable action.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('Saved as index.zip (19.7 MB)'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);

    // Still visible just before the timeout.
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Saved as index.zip (19.7 MB)'), findsOneWidget);

    // Gone once the timeout and the exit animation have run.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Saved as index.zip (19.7 MB)'), findsNothing);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets(
    'a second confirmation replaces the first instead of stacking',
    (tester) async {
      final messengerKey = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: messengerKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      final messenger = messengerKey.currentState!;

      // First download finishes.
      messenger.clearSnackBars();
      messenger.showSnackBar(
        buildDownloadSavedSnackBar(
          message: 'Saved as index.zip (19.7 MB)',
          onShare: () {},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(SnackBar), findsOneWidget);

      // A second download finishes while the first is still on screen. The
      // downloader clears the queue before showing, exactly as `_showSavedSnack`
      // does, so the student must still see a single bar carrying the new text.
      messenger.clearSnackBars();
      messenger.showSnackBar(
        buildDownloadSavedSnackBar(
          message: 'Saved as other.zip (1.0 MB)',
          onShare: () {},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Saved as other.zip (1.0 MB)'), findsOneWidget);
      expect(find.text('Saved as index.zip (19.7 MB)'), findsNothing);
    },
  );
}
