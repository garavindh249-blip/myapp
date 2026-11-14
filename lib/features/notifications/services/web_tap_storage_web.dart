import 'dart:convert';

import 'package:web/web.dart' as web;

/// The key `web/index.html` parks a service-worker tap under.
String kPendingWebTapKey = 'spa_pending_notification';

/// Reads the parked route and clears it, so it is handled exactly once.
///
/// This file is only ever compiled for the web: it is reached through the
/// conditional export in `web_tap_storage.dart`, which picks the stub
/// everywhere else. That indirection is not optional — importing `package:web`
/// directly from shared code breaks the Android build, because `dart:js_interop`
/// does not exist on a mobile target and the failure surfaces as a wall of
/// errors from deep inside the package.
Future<Map<String, dynamic>?> takePendingWebTapRaw() async {
  try {
    final storage = web.window.localStorage;
    final raw = storage.getItem(kPendingWebTapKey);
    if (raw == null || raw.isEmpty) return null;
    storage.removeItem(kPendingWebTapKey);

    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return decoded.cast<String, dynamic>();
  } catch (_) {
    // localStorage missing or disabled (private mode): nothing is pending.
    return null;
  }
}
