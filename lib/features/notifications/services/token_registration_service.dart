import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb, kDebugMode;

import '../data/device_token_repository.dart'
    show kWebServiceWorkerPath, kWebPushVapidKey;
import '../data/push_api.dart';
import '../data/push_diagnostics.dart';
import 'push_service.dart';

/// Where the notification permission currently stands.
enum PushPermission {
  /// Not read yet.
  unknown,

  /// The OS / browser allows notifications.
  granted,

  /// Refused. On Android this is permanent in-app; only Settings can undo it.
  denied,

  /// The platform cannot deliver push for this build (e.g. incognito Chrome).
  unavailable,
}

/// Owns the whole "get a token into fcm_tokens" journey.
///
/// Deliberately has NO on/off switch. Push is registered silently; the only
/// thing the user controls is the operating-system permission, which the app
/// asks for once and then reports on if it was refused.
class PushRegistrationService {
  PushRegistrationService({
    FirebaseMessaging? messaging,
    PushService? push,
    this.diagnostics,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _push = push ?? PushService();

  final FirebaseMessaging _messaging;
  final PushService _push;

  /// Where outcomes are recorded for the on-screen diagnostics. Optional, so
  /// the service is still usable in tests and from `signOut`.
  final PushDiagnostics? diagnostics;

  bool _started = false;

  /// What this device should be recorded as in `fcm_tokens`.
  String get _platform => kIsWeb ? 'web' : 'android';

  /// The current OS/browser permission, read without prompting.
  Future<PushPermission> currentPermission() async {
    try {
      final settings = await _messaging.getNotificationSettings();
      return switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized => PushPermission.granted,
        AuthorizationStatus.provisional => PushPermission.granted,
        AuthorizationStatus.denied => PushPermission.denied,
        _ => PushPermission.unknown,
      };
    } catch (_) {
      return PushPermission.unknown;
    }
  }

  /// Asks for permission and, if granted, registers the token.
  ///
  /// MUST be called from a user gesture on the web: Chrome refuses a
  /// permission request that did not originate from a tap. On Android it is
  /// safe to call automatically once, because the system only shows the dialog
  /// the first time.
  Future<PushPermission> requestAndRegister() async {
    // The channel must exist before anything is shown on it.
    if (!kIsWeb) {
      try {
        await _push.ensureChannel();
      } catch (_) {
        // A missing channel must not stop the registration.
      }
    }

    PushPermission permission;
    try {
      final settings = await _messaging.requestPermission();
      permission = switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized => PushPermission.granted,
        AuthorizationStatus.provisional => PushPermission.granted,
        AuthorizationStatus.denied => PushPermission.denied,
        _ => PushPermission.unknown,
      };
    } catch (_) {
      permission = PushPermission.unknown;
    }

    if (permission == PushPermission.granted) {
      await _registerCurrentToken();
    }
    return permission;
  }

  /// Registers the token this device already has, without prompting.
  ///
  /// Called on every launch while signed in, and whenever FCM rotates the
  /// token. A failure is silent: the next launch tries again.
  Future<bool> registerSilently() async {
    final permission = await currentPermission();
    if (permission != PushPermission.granted) return false;
    return _registerCurrentToken();
  }

  /// Asks for the token and upserts it server-side.
  Future<bool> _registerCurrentToken() async {
    try {
      final token = await _acquireToken();
      if (token == null || token.isEmpty) return false;

      final result = await registerDeviceToken(
        token: token,
        platform: _platform,
        diagnostics: diagnostics,
      );
      return result.ok;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _acquireToken() async {
    if (!kIsWeb) return _messaging.getToken();

    // Chrome needs the VAPID key and the service worker path; an incognito
    // window simply returns nothing, which is reported as "unavailable".
    return _messaging.getToken(
      vapidKey: kWebPushVapidKey,
      serviceWorkerScriptPath: kWebServiceWorkerPath,
    );
  }

  /// Watches for token rotation, which happens after a reinstall, a factory
  /// reset or an app restore.
  void startRefreshListener() {
    if (_started) return;
    _started = true;

    _messaging.onTokenRefresh.listen((refreshed) async {
      if (kDebugMode) debugPrint('[push] token rotated, re-registering');
      try {
        final result = await registerDeviceToken(
          token: refreshed,
          platform: _platform,
          diagnostics: diagnostics,
        );
        if (kDebugMode) debugPrint('[push] re-register ok=${result.ok}');
      } catch (_) {
        // Never surface this: a failed refresh must not break the stream.
      }
    });
  }

  /// Removes this device's token on logout.
  ///
  /// MUST run BEFORE `FirebaseAuth.signOut()`, because the server derives the
  /// uid from the ID token and there is no token to present afterwards. A
  /// failure is ignored on purpose: it must never block signing out.
  Future<void> unregisterCurrentToken() async {
    try {
      final token = await _acquireToken();
      if (token == null || token.isEmpty) return;
      await registerDeviceToken(
        token: token,
        platform: _platform,
        unregister: true,
      );
    } catch (_) {
      // Best effort by design.
    }
  }

  /// Sends the owner's test push to this device only.
  Future<PushResult> sendTestPush() => sendPushNotification(
    kind: PushKind.test,
    // Unique per press, so pressing twice really sends twice.
    eventId: 'test-${DateTime.now().millisecondsSinceEpoch}',
    diagnostics: diagnostics,
  );
}
