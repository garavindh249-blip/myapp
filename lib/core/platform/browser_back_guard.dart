import 'browser_back_guard_stub.dart'
    if (dart.library.js_interop) 'browser_back_guard_web.dart' as impl;

/// Absorbs the browser's Back button so it walks the tab shell instead of
/// unloading the app.
///
/// WHY THIS EXISTS
/// ---------------
/// [HomeShell] renders all four tabs on the SINGLE `/home` route (an
/// IndexedStack), so switching tab adds no browser history entry. On Android
/// the shell's `PopScope` catches a system back press and returns to the first
/// tab. A browser Back press is not a route pop at all — nothing calls
/// `PopScope` — so on Flutter Web it walked straight past the app's one history
/// entry and unloaded it: back from the Profile tab landed on `about:blank`,
/// which looks exactly like "the app closed".
///
/// This guard closes that gap on web only. The platform implementation is
/// chosen by the conditional import above: a real history guard on web, and a
/// silent no-op everywhere else, where `PopScope` already does the job.
///
/// The interface is deliberately tiny so [HomeShell] can stay readable and the
/// widget tests keep using the no-op stub.
abstract class BrowserBackGuard {
  /// Starts listening. [onBack] runs on every Back press that reaches the
  /// browser: return `true` when the shell took it (the tab went back to the
  /// first one), or `false` to let the router/browser handle it — a pushed
  /// sub-page such as About owns its own Back press, and so does the final
  /// press on the first tab, which leaves the app.
  void install(bool Function() onBack);

  /// Tells the guard which tab is visible. Only an interior tab (anything but
  /// the first) is protected, because Back on the first tab is the user
  /// leaving the app — which is what Android does too.
  void tabChanged(int index);

  /// Stops listening. Safe to call more than once.
  void dispose();
}

/// The guard for the current platform.
BrowserBackGuard createBrowserBackGuard() => impl.createBrowserBackGuard();
