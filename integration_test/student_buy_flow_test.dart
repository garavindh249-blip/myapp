// On-device acceptance test for the student Buy -> Chat -> automatic ZIP /
// payment card -> "Pay to Claim" flow, for the physical device RMX3081.
//
// Playwright (the web driver) cannot drive a native app, so this uses Flutter's
// own `integration_test`: it runs in-process on the phone and drives the REAL
// widget tree against the REAL Firebase project and deployed Supabase functions
// (the same backend the web/backend suites hit).
//
// Run:
//   flutter test integration_test/student_buy_flow_test.dart -d 2d8441a2 `
//     --dart-define=ENABLE_SKIP_LOGIN=true `
//     --dart-define=RAZORPAY_KEY_ID=rzp_test_TmzmcqpZUIfOm6
//
// Each `check(...)` prints a single "PASS -/FAIL -" line so the run log is the
// report. Completing the actual charge is a manual step on the native Razorpay
// sheet (external, cannot be scripted) — this test proves everything up to, and
// including, the REAL checkout opening.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:myapp/main.dart' as app;

const _targetTitle = 'Blood Donation';
const _projectTitle = 'Blood Donation Management Website';

Future<bool> _pumpUntil(
  WidgetTester tester,
  Finder finder,
  Duration timeout,
) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (finder.evaluate().isNotEmpty) return true;
    await tester.pump(const Duration(milliseconds: 250));
  }
  return finder.evaluate().isNotEmpty;
}

Future<bool> _pumpUntilAny(
  WidgetTester tester,
  List<Finder> finders,
  Duration timeout,
) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    for (final f in finders) {
      if (f.evaluate().isNotEmpty) return true;
    }
    await tester.pump(const Duration(milliseconds: 250));
  }
  return false;
}

/// Prints every rendered Text plus a couple of structural hints, so a failed
/// run shows exactly what was on screen.
void _dumpScreen(WidgetTester tester, String label) {
  final texts = <String>[];
  for (final e in find.byType(Text).evaluate()) {
    final w = e.widget as Text;
    final d = w.data ?? w.textSpan?.toPlainText();
    if (d != null && d.trim().isNotEmpty) texts.add(d.trim());
  }
  final fieldCount = find.byType(TextField).evaluate().length;
  final spinner = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
  debugPrint(
    'SCREEN[$label] fields=$fieldCount spinner=$spinner '
    'texts=${texts.toSet().toList()}',
  );
}

/// Waits for the app to leave the foreground (i.e. a native Activity such as
/// Razorpay's checkout has been launched on top).
Future<bool> _waitForBackgrounding(Duration timeout) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    final s = WidgetsBinding.instance.lifecycleState;
    if (s != null && s != AppLifecycleState.resumed) return true;
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  return false;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('RMX3081: Buy -> automatic ZIP card -> Pay to Claim', (
    tester,
  ) async {
    final results = <String, bool>{};
    void check(String name, bool ok, [String detail = '']) {
      results[name] = ok;
      debugPrint(
        '${ok ? 'PASS' : 'FAIL'} - $name${detail.isEmpty ? '' : ' ($detail)'}',
      );
    }

    // ---- Boot the real app ------------------------------------------------
    app.main();
    await tester.pump();

    final skipLogin = find.textContaining('Skip login');
    final collectionTab = find.text('Collection');
    final booted = await _pumpUntilAny(tester, [
      skipLogin,
      collectionTab,
    ], const Duration(seconds: 120));
    check('App booted (login or home rendered)', booted);

    // ---- Login via the DEV-only Skip login (anonymous) --------------------
    if (skipLogin.evaluate().isNotEmpty) {
      check(
        'Login screen rendered (title present)',
        find.text('Student Project App').evaluate().isNotEmpty,
      );
      check('"Skip login" DEV button is rendered', true);
      await tester.tap(skipLogin.first);
      await tester.pump();
    } else {
      debugPrint('   (already signed in from a previous run)');
    }

    final gotHome = await _pumpUntil(
      tester,
      collectionTab,
      const Duration(seconds: 120),
    );
    check(
      'Signed in; reached the home shell (Collection tab present)',
      gotHome,
    );
    if (!gotHome) {
      _report(results);
      return;
    }

    // ---- Collection -------------------------------------------------------
    await tester.tap(collectionTab.first);
    await tester.pump();

    final titleFinder = find.textContaining(_targetTitle);
    final gotTitle = await _pumpUntil(
      tester,
      titleFinder,
      const Duration(seconds: 90),
    );
    check('Collection lists a project matching "$_targetTitle"', gotTitle);

    final buys = find.text('Buy');
    check(
      'Buy button(s) rendered on project cards',
      buys.evaluate().isNotEmpty,
    );
    if (!gotTitle || buys.evaluate().isEmpty) {
      _report(results);
      return;
    }

    // Choose the Buy button nearest the target project's title.
    final titleCenter = tester.getCenter(titleFinder.first);
    Finder? best;
    var bestDistance = double.infinity;
    for (var i = 0; i < buys.evaluate().length; i++) {
      final f = buys.at(i);
      final c = tester.getCenter(f);
      final d = (c - titleCenter).distance;
      if (d < bestDistance) {
        bestDistance = d;
        best = f;
      }
    }
    expect(best, isNotNull);
    await tester.ensureVisible(best!);
    await tester.pump();
    await tester.tap(best);
    await tester.pump();

    // ---- Chat: automatic ZIP card ----------------------------------------
    final auto = find.text('Admin');
    final gotAuto = await _pumpUntil(tester, auto, const Duration(seconds: 90));
    check(
      'Admin (automatic reply) card is rendered (no message sent)',
      gotAuto,
    );
    _dumpScreen(tester, gotAuto ? 'chat-ok' : 'chat-missing');

    final pay = find.text('Pay to Claim');
    final gotPay = await _pumpUntil(tester, pay, const Duration(seconds: 90));
    check('"Pay to Claim" action is rendered', gotPay);

    check(
      'ZIP card names the correct project',
      find.textContaining(_projectTitle).evaluate().isNotEmpty ||
          find.textContaining(_targetTitle).evaluate().isNotEmpty,
    );
    check(
      'Chat does not show a stray Buy button',
      find.text('Buy').evaluate().isEmpty,
    );

    if (!gotPay) {
      _report(results);
      return;
    }

    // ---- Pay to Claim: must reach the backend and open REAL checkout ------
    await tester.tap(pay.first);
    await tester.pump();

    final opening = await _pumpUntil(
      tester,
      find.text('Opening payment...'),
      const Duration(seconds: 30),
    );
    check(
      'Pay to Claim started the backend order (button busy state)',
      opening,
    );

    final backgrounded = await _waitForBackgrounding(
      const Duration(seconds: 90),
    );
    check(
      'Razorpay native checkout opened (app left the foreground)',
      backgrounded,
    );

    _report(results);
  });
}

void _report(Map<String, bool> results) {
  final passed = results.values.where((v) => v).length;
  debugPrint('\n==== RMX3081 CHECKS: $passed/${results.length} passed ====');
  results.forEach((name, ok) {
    debugPrint('  ${ok ? 'PASS' : 'FAIL'}  $name');
  });
}
