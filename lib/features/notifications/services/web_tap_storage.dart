/// Web-only storage for a notification tap the service worker handed over.
///
/// `package:web` cannot be imported from code that also compiles for Android:
/// it pulls in `dart:js_interop`, which does not exist on a mobile target. The
/// analyzer does not report that (the package is perfectly valid on its own),
/// and the failure only shows up as a wall of errors from inside the package
/// when the Android build runs — so the web implementation is kept behind this
/// conditional export and every other platform gets a stub that finds nothing.
///
/// The stub is used everywhere except the web, where it is swapped for the
/// `_web` implementation.
library;

export 'web_tap_storage_stub.dart'
    if (dart.library.js_interop) 'web_tap_storage_web.dart';
