import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Only the enum is needed here; the service itself would be a cycle.
import '../services/token_registration_service.dart' show PushPermission;

/// Why push is not working, in one place, ON SCREEN.
///
/// CHANGED (Step 10). Every previous diagnostic was behind `if (kDebugMode)`,
/// and `kDebugMode` is a compile-time `false` in a release build — so on the
/// APK you actually install, every log line was compiled out and there was
/// nothing at all to read. That is why "notifications do not arrive" was
/// impossible to diagnose from the device.
///
/// This store is the primary proof. It is visible in a release build, needs no
/// logcat, and shows exactly which stage failed.
class PushDiagnostics {
  /// Permission as the OS/browser reports it.
  PushPermission permission = PushPermission.unknown;

  /// First 6 characters of this device's token, or null when there is none.
  /// Six characters are enough to prove a token exists and to match it against
  /// the `fcm_tokens` table; they are useless to anyone who has not got it.
  String? tokenPrefix;
  int tokenLength = 0;

  DateTime? lastRegisterAt;
  String? lastRegisterReason;

  DateTime? lastSendAt;
  String? lastSendReason;
  int lastTokens = 0;
  int lastSent = 0;
  int lastFailed = 0;

  /// FCM's own error code, e.g. UNREGISTERED / INVALID_ARGUMENT /
  /// SENDER_ID_MISMATCH. Never the error body.
  String? fcmStatus;
  int? fcmHttpStatus;

  /// Whether the server resolved an owner uid, and how many token rows it has.
  bool? ownerResolved;
  int? ownerTokenRows;

  /// Set when the last attempt never reached the server.
  String? transportError;
}

/// The single diagnostics instance for this app session.
///
/// Held as a plain singleton rather than only through Riverpod because the
/// call sites that matter (ChatRepository, RequestRepository) are plain
/// classes with no `ref`. The provider below hands out this same instance, so
/// the screen and the repositories always agree.
PushDiagnostics get pushDiagnostics => _global;
PushDiagnostics _global = PushDiagnostics();

/// Replaces the singleton. Only the test harness needs this.
void setPushDiagnosticsForTesting(PushDiagnostics d) => _global = d;

/// The same instance, exposed to Riverpod.
final pushDiagnosticsProvider = Provider<PushDiagnostics>(
  (ref) => pushDiagnostics,
);

/// Records an outcome so the Notification status screen can show it.
void recordRegister(PushDiagnostics d, String reason, {String? token}) {
  d.lastRegisterAt = DateTime.now();
  d.lastRegisterReason = reason;
  if (token != null) {
    d.tokenLength = token.length;
    d.tokenPrefix = token.length <= 6 ? token : token.substring(0, 6);
  }
  if (reason == 'tableMissing') d.transportError = null;

  // Deliberately NOT gated on kDebugMode: a release build compiles that away,
  // which is what made this un-diagnosable. The line carries a reason and
  // nothing else — no token, no uid, no message content.
  debugPrint('[push] register reason=$reason');
}

/// Records a send outcome.
void recordSend(
  PushDiagnostics d, {
  required String reason,
  int tokens = 0,
  int sent = 0,
  int failed = 0,
  String? fcmStatus,
  int? fcmHttpStatus,
  bool? ownerResolved,
  int? ownerTokenRows,
}) {
  d.lastSendAt = DateTime.now();
  d.lastSendReason = reason;
  d.lastTokens = tokens;
  d.lastSent = sent;
  d.lastFailed = failed;
  d.fcmStatus = fcmStatus;
  d.fcmHttpStatus = fcmHttpStatus;
  d.ownerResolved = ownerResolved;
  d.ownerTokenRows = ownerTokenRows;
  if (reason != 'network') d.transportError = null;

  // Reason and counts only. No token, no uid, no title or message body.
  debugPrint(
    '[push] send reason=$reason tokens=$tokens sent=$sent failed=$failed'
    '${fcmStatus != null ? ' fcm=$fcmStatus' : ''}'
    '${ownerResolved != null ? ' ownerResolved=$ownerResolved' : ''}',
  );
}

/// Records that the request never reached the server.
void recordTransportError(PushDiagnostics d, String stage) {
  d.transportError = stage;
  debugPrint('[push] transport stage=$stage');
}

/// Human label for a server reason.
String pushReasonLabel(String? reason) {
  switch (reason) {
    case 'sent':
      return 'Delivered';
    case 'noTokens':
      return 'No device registered';
    case 'tableMissing':
      return 'fcm_tokens table missing';
    case 'tokenInvalid':
      return 'Device token dead, removed';
    case 'fcmRejected':
      return 'Firebase rejected the push';
    case 'rateLimited':
      return 'Rate limited, wait a minute';
    case 'authFailed':
      return 'Sign-in expired';
    case 'ownerNotConfigured':
      return 'OWNER_UIDS resolved to nothing';
    case 'duplicate':
      return 'Already delivered';
    case 'badInput':
      return 'Rejected as invalid';
    case 'network':
      return 'Could not reach the server';
    case null:
      return 'Not tried yet';
    default:
      return reason;
  }
}
