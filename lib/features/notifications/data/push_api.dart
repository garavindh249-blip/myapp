import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../../chat/data/media_api.dart' show kChatFunctionsBaseUrl;
import 'push_diagnostics.dart';

/// Why a push was not delivered, in the server's own words.
enum PushReason {
  sent,
  noTokens,
  tokenInvalid,
  fcmRejected,
  rateLimited,
  authFailed,
  ownerNotConfigured,
  badInput,

  /// The `fcm_tokens` table does not exist: fcm_tokens.sql was never run.
  tableMissing,

  /// Already delivered inside the dedupe window.
  duplicate,

  /// A transport problem, so the server was never reached.
  network,
}

/// Outcome of one `send-push` call.
class PushResult {
  final PushReason reason;
  final int tokens;
  final int sent;
  final int failed;

  /// FCM's own error code, e.g. UNREGISTERED. Status only, never the body.
  final String? fcmStatus;
  final int? fcmHttpStatus;

  /// Whether the server resolved an owner uid, and how many token rows it has.
  /// Both are reported so "the owner is not configured" can be told apart from
  /// "the owner has no device registered", which look identical from outside.
  final bool? ownerResolved;
  final int? ownerTokenRows;

  PushResult({
    required this.reason,
    this.tokens = 0,
    this.sent = 0,
    this.failed = 0,
    this.fcmStatus,
    this.fcmHttpStatus,
    this.ownerResolved,
    this.ownerTokenRows,
  });

  bool get ok => reason == PushReason.sent;

  /// Plain words for the UI. Never a raw code.
  String get message {
    switch (reason) {
      case PushReason.sent:
        return 'Sent to $sent device${sent == 1 ? '' : 's'}. '
            'Check this device\'s notification shade.';
      case PushReason.noTokens:
        return 'No device registered on your account.\n\n'
            'Open the app on that device and allow notifications once, then '
            'try again. The in-app bell works either way.';
      case PushReason.tableMissing:
        return 'The fcm_tokens table is missing on the server.\n\n'
            'This is a setup problem, not a device problem. Run '
            'supabase/fcm_tokens.sql once in the Supabase SQL editor.';
      case PushReason.tokenInvalid:
        return 'That device is no longer registered with Google '
            '(usually an uninstall). We removed it — open the app again on '
            'that device to re-register.';
      case PushReason.fcmRejected:
        return 'Firebase rejected the push'
            '${fcmStatus != null ? ' ($fcmStatus)' : ''}. '
            'Check the Firebase Admin role on the server account.';
      case PushReason.rateLimited:
        return 'Too many requests just now. Wait a minute and try again.';
      case PushReason.authFailed:
        return 'Your sign-in session expired. Sign in again and retry.';
      case PushReason.ownerNotConfigured:
        return 'The developer account is not configured for notifications, '
            'so nobody could be reached. OWNER_UIDS resolved to nothing.';
      case PushReason.badInput:
        return 'The request was rejected as invalid.';
      case PushReason.duplicate:
        return 'This event was already delivered moments ago, so it was not '
            'sent twice.';
      case PushReason.network:
        return 'Could not reach the server. Check your connection.';
    }
  }
}

/// Every reason `send-push` may return.
///
/// Anything outside this set becomes `network` rather than being printed, so a
/// future server change can never leak a token, uid or message into the log.
Set<String> _pushReasons = {
  'sent',
  'noTokens',
  'tokenInvalid',
  'fcmRejected',
  'rateLimited',
  'authFailed',
  'ownerNotConfigured',
  'badInput',
  'tableMissing',
  'duplicate',
};

PushReason _reasonFrom(Map<String, dynamic> body) {
  final raw = body['reason'];
  if (raw is! String || !_pushReasons.contains(raw)) return PushReason.network;
  return PushReason.values.firstWhere(
    (r) => r.name == raw,
    orElse: () => PushReason.network,
  );
}

Future<Map<String, dynamic>> _postJson(
  String path,
  Map<String, dynamic> body,
) async {
  final response = await http
      .post(
        Uri.parse('$kChatFunctionsBaseUrl/$path'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      )
      .timeout(Duration(seconds: 15));

  Map<String, dynamic> decoded = <String, dynamic>{};
  try {
    final parsed = jsonDecode(response.body);
    if (parsed is Map) decoded = parsed.cast<String, dynamic>();
  } catch (_) {
    // A non-JSON body is treated as "no fields"; status is logged separately.
  }
  return decoded;
}

/// The five notification kinds the server knows how to phrase.
enum PushKind {
  chatMessage('chat_message'),
  newRequest('new_request'),
  requestStatus('request_status'),
  priceQuote('price_quote'),
  test('test');

  const PushKind(this.wire);
  final String wire;
}

/// Asks `send-push` to deliver a push.
///
/// NEVER throws and NEVER blocks the caller's own action: a notification is a
/// courtesy, so a failure here must never roll back a message the user already
/// sent. The Firestore write happens first and independently.
///
/// [recipientId] is only honoured when the signed-in account is the owner. A
/// student's value is ignored by the server and the owner is contacted instead.
///
/// [eventId] must be UNIQUE per real-world event — a chat message document id,
/// or a request id plus a status/price version. It is the server's dedupe key,
/// so two different messages can never suppress each other, while a genuine
/// retry of the same event is delivered only once.
Future<PushResult> sendPushNotification({
  required PushKind kind,
  String? recipientId,
  String? chatId,
  String? requestId,
  String? eventId,
  PushDiagnostics? diagnostics,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    return PushResult(reason: PushReason.authFailed);
  }

  // Only the allow-listed keys ever leave the device.
  final data = <String, String>{};
  if (chatId != null && chatId.trim().isNotEmpty && chatId.length <= 128) {
    data['chatId'] = chatId.trim();
  }
  if (requestId != null &&
      requestId.trim().isNotEmpty &&
      requestId.length <= 128) {
    data['requestId'] = requestId.trim();
  }
  if (eventId != null && eventId.trim().isNotEmpty && eventId.length <= 128) {
    data['eventId'] = eventId.trim();
  }

  try {
    // A fresh token: this runs right after a write, which is exactly when a
    // stale cached token would produce a spurious 401.
    final token = await user.getIdToken(true);
    if (token == null) {
      return PushResult(reason: PushReason.authFailed);
    }

    final body = <String, dynamic>{
      'type': kind.wire,
      'callerIdToken': token,
      if (recipientId != null && recipientId.isNotEmpty)
        'recipientId': recipientId,
      if (data.isNotEmpty) 'data': data,
    };

    final decoded = await _postJson('send-push', body);
    final result = PushResult(
      reason: _reasonFrom(decoded),
      tokens: (decoded['tokens'] as num?)?.toInt() ?? 0,
      sent: (decoded['sent'] as num?)?.toInt() ?? 0,
      failed: (decoded['failed'] as num?)?.toInt() ?? 0,
      fcmStatus: decoded['fcmStatus'] as String?,
      fcmHttpStatus: (decoded['fcmHttpStatus'] as num?)?.toInt(),
      ownerResolved: decoded['ownerResolved'] as bool?,
      ownerTokenRows: (decoded['ownerTokenRows'] as num?)?.toInt(),
    );

    // Records onto the app-wide singleton, so the Notification status screen
    // shows the outcome even when the call came from a plain repository with no
    // Riverpod `ref`.
    recordSend(
      diagnostics ?? pushDiagnostics,
      reason: result.reason.name,
      tokens: result.tokens,
      sent: result.sent,
      failed: result.failed,
      fcmStatus: result.fcmStatus,
      fcmHttpStatus: result.fcmHttpStatus,
      ownerResolved: result.ownerResolved,
      ownerTokenRows: result.ownerTokenRows,
    );

    return result;
  } catch (_) {
    recordTransportError(diagnostics ?? pushDiagnostics, 'send-push');
    return PushResult(reason: PushReason.network);
  }
}

/// Result of a `register-token` call.
class TokenRegistrationResult {
  final bool ok;
  final PushReason reason;

  const TokenRegistrationResult({required this.ok, required this.reason});

  static const failed = TokenRegistrationResult(
    ok: false,
    reason: PushReason.network,
  );
}

/// Registers (or removes) this device's FCM token for the signed-in user.
///
/// The caller only ever writes its OWN uid: the server derives it from the
/// verified Firebase ID token and ignores anything sent here.
Future<TokenRegistrationResult> registerDeviceToken({
  required String token,
  required String platform,
  bool unregister = false,
  PushDiagnostics? diagnostics,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    return TokenRegistrationResult(
      ok: false,
      reason: PushReason.authFailed,
    );
  }

  try {
    final idToken = await user.getIdToken(true);
    if (idToken == null) {
      return TokenRegistrationResult(
        ok: false,
        reason: PushReason.authFailed,
      );
    }

    final body = <String, dynamic>{
      'token': token,
      'platform': platform,
      'callerIdToken': idToken,
      if (unregister) 'action': 'unregister',
    };

    final decoded = await _postJson('register-token', body);
    final reason = _reasonFrom(
      decoded.isEmpty ? <String, dynamic>{'reason': 'sent'} : decoded,
    );
    final ok = decoded['ok'] == true || reason == PushReason.sent;

    // Recorded on screen AND printed, so the state is visible without logcat.
    // The token itself is NEVER logged, only that a call happened.
    if (!unregister) {
      recordRegister(diagnostics ?? pushDiagnostics, reason.name, token: token);
    }
    debugPrint(
      '[push] register action=${unregister ? 'unregister' : 'register'} '
      'ok=$ok reason=${reason.name}',
    );

    return TokenRegistrationResult(ok: ok, reason: reason);
  } catch (_) {
    recordTransportError(diagnostics ?? pushDiagnostics, 'register-token');
    debugPrint('[push] register ok=false reason=network');
    return TokenRegistrationResult.failed;
  }
}
