import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'browser_back_guard.dart';

/// Flutter Web: keeps Back inside the app.
BrowserBackGuard createBrowserBackGuard() => _WebBrowserBackGuard();

class _WebBrowserBackGuard implements BrowserBackGuard {
  bool Function()? _onBack;
  JSFunction? _listener;

  /// Whether a sentinel entry is currently sitting on top of the app's history.
  bool _sentinelPending = false;

  @override
  void install(bool Function() onBack) {
    _onBack = onBack;

    void handlePop(web.Event event) => _handlePop();

    _listener = handlePop.toJS;
    web.window.addEventListener('popstate', _listener);
  }

  @override
  void tabChanged(int index) {
    // Back on the first tab is the browser's own (the user is leaving), which
    // matches Android, so only interior tabs get a sentinel.
    if (index == 0) return;

    // One sentinel is enough: several would only queue up useless Back presses.
    if (_sentinelPending) return;

    // A SAME-URL history entry. Popping it leaves the location unchanged, so
    // the router has nothing to restore and the document is never unloaded —
    // the pop arrives as a `popstate` we can absorb. A real navigation entry
    // would have the browser restore the page below and unload the app, which
    // is precisely the bug.
    web.window.history.pushState(null, '', web.window.location.href);
    _sentinelPending = true;
  }

  void _handlePop() {
    // Not our entry: a Back that already left the app's history.
    if (!_sentinelPending) return;

    final handled = _onBack?.call() ?? false;
    if (handled) {
      _sentinelPending = false;
      return;
    }

    // Not ours after all: a pushed sub-page (About, a project, a chat) or the
    // router popped something. That pop consumed the sentinel, so put an
    // equivalent one back — otherwise the NEXT Back from an interior tab would
    // unload the app again.
    web.window.history.pushState(null, '', web.window.location.href);
  }

  @override
  void dispose() {
    final listener = _listener;
    if (listener != null) {
      web.window.removeEventListener('popstate', listener);
      _listener = null;
    }
    _onBack = null;
    _sentinelPending = false;
  }
}
