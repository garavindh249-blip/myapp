import 'browser_back_guard.dart';

/// Mobile/desktop: the browser history does not exist here.
///
/// Nothing to absorb — a system back press goes through the shell's `PopScope`,
/// which already returns to the first tab. Every method is intentionally a
/// no-op so the shell can call it unconditionally on every platform.
BrowserBackGuard createBrowserBackGuard() => _NoopBrowserBackGuard();

class _NoopBrowserBackGuard implements BrowserBackGuard {
  @override
  void install(bool Function() onBack) {}

  @override
  void tabChanged(int index) {}

  @override
  void dispose() {}
}
