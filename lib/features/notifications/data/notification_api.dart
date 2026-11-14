import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
// RELEASED (Step 9): these diagnostics are gated on kDebugMode because
// `debugPrint` is NOT stripped from a release build. Nothing below prints a
// token or personal data — only an HTTP status and the function's own machine
// code — but they should not ship to logcat at all.
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:http/http.dart' as http;

/// Base URL of the deployed Supabase Edge Functions.
///
/// Re-exported from the chat feature so notification code does not have to
/// reach across features for a URL that is already defined once.
import '../../chat/data/media_api.dart' show kChatFunctionsBaseUrl;

/// The events the Edge Function knows how to prove.
enum PushEventType {
  chatMessage('chat_message'),
  newRequest('new_request'),
  requestUpdate('request_update'),

  /// The diagnostic button. Targets ONLY the caller.
  test('test');

  const PushEventType(this.wire);
  final String wire;
}

/// Asks the Edge Function to deliver a push for an event that just happened.
///
/// Only the event reference is sent — never a recipient, a title or a body.
/// The function re-reads the document as this caller and decides both the
/// recipient and the wording, so a compromised client cannot aim a notification
/// at somebody else's chat.
///
/// Deliberately never throws: the message, request or status change has already
/// been written to Firestore, so a failed push must not roll that back or
/// surface as an error to the user. One retry on a server-side failure, then
/// give up quietly.
Future<void> notifyPush({
  required PushEventType type,
  String? chatId,
  String? messageId,
  String? requestId,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  final payload = <String, dynamic>{'type': type.wire};
  if (chatId != null && chatId.isNotEmpty) payload['chatId'] = chatId;
  if (messageId != null && messageId.isNotEmpty) {
    payload['messageId'] = messageId;
  }
  if (requestId != null && requestId.isNotEmpty) {
    payload['requestId'] = requestId;
  }

  final uri = Uri.parse('$kChatFunctionsBaseUrl/notify-push');

  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      // A fresh token per attempt: the retry may be the first request after a
      // long background period, and this call is exactly when a stale token
      // would produce a spurious 401.
      final token = await user.getIdToken(true);
      if (token == null) return;

      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(Duration(seconds: 10));

      // Diagnostics, and ONLY diagnostics: the HTTP status, the function's own
      // machine code, and its short reason. Never a token, never a uid or
      // email, never a title or body, never the response text itself. Without
      // this line every server-side failure was indistinguishable from success,
      // which is exactly why a broken push looked like a user who had
      // notifications switched off — and why "owner not configured" looked
      // identical to "your message was too old".
      _logOutcome(
        type,
        response.statusCode,
        _codeOf(response.body),
        _reasonOf(response.body),
      );

      if (response.statusCode == 200) return;

      // 4xx is a decision, not a hiccup: retrying would only fail again.
      if (response.statusCode >= 400 && response.statusCode < 500) return;

      if (attempt == 0) {
        await Future<void>.delayed(Duration(milliseconds: 600));
      }
    } catch (error) {
      // Offline, DNS failure, timeout: the write already succeeded, so the
      // only correct behaviour is to stay quiet — but the reason is still
      // logged, because it is the difference between "the network dropped"
      // and "the function was never reached".
      if (kDebugMode) {
        debugPrint('[notifyPush] $type -> transport error: $error');
      }
      return;
    }
  }
}

/// The function's own machine code, or nothing.
///
/// Parsed defensively and reduced to a single short token so a malformed body
/// can never dump arbitrary content into the device log.
String? _codeOf(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final code = decoded['code'];
    if (code is! String || code.isEmpty || code.length > 40) return null;
    return RegExp(r'^[a-zA-Z_]+$').hasMatch(code) ? code : null;
  } catch (_) {
    return null;
  }
}

/// The function's short failure reason, or nothing.
///
/// Same defensive treatment as [_codeOf]. It is deliberately NOT logged from the
/// raw response: an allow-list means only the reasons the function is known to
/// emit can ever reach the device log, so a future change that put a message
/// body, an email or a token in this field would be silently dropped rather
/// than printed.
String? _reasonOf(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final reason = decoded['reason'];
    if (reason is! String) return null;
    if (!_knownReasons.contains(reason)) return '<unexpected>';
    return reason;
  } catch (_) {
    return null;
  }
}

/// Every reason `notify-push` is allowed to return.
///
/// If a reason is not in this set it is NOT logged — it is replaced by
/// `<unexpected>`. This is the guarantee that no token, uid, email or message
/// text can reach the log even if the server changes.
Set<String> _knownReasons = {
  'sent',
  'duplicate',
  'noDevices',
  'notDelivered',
  'fcmRejected',
  'deviceReadFailed',
  'eventNotFound',
  'notYourEvent',
  'ownerNotConfigured',
  'ownerLookupFailed',
  'ownerNotResolved',
  'rateLimited',
  'methodNotAllowed',
  'invalidJson',
  'invalidToken',
  'missingToken',
  'verificationFailed',
  'serviceAccountUnavailable',
  'originNotAllowed',
};

void _logOutcome(PushEventType type, int status, String? code, String? reason) {
  if (kDebugMode) {
    // Status, code and reason ONLY. No token, no uid, no email, no title or
    // body, and never the response body itself.
    debugPrint(
      '[notifyPush] ${type.wire} -> HTTP $status'
      '${code != null ? ' code=$code' : ' code=<none>'}'
      '${reason != null ? ' reason=$reason' : ' reason=<none>'}',
    );
  }
}

/// The outcome of the "Send test notification" button, already phrased for the
/// user. `sent` is false only when nothing could be delivered.
class TestPushResult {
  TestPushResult({required this.sent, required this.message});

  final bool sent;
  final String message;
}

/// Asks the function to push to this device only.
///
/// The function targets the caller's own uid from the verified token and takes
/// no chat or request reference, so it cannot be used to message anyone else.
Future<TestPushResult> sendTestNotification() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    return TestPushResult(sent: false, message: 'You are not signed in.');
  }

  try {
    final token = await user.getIdToken(true);
    if (token == null) {
      return TestPushResult(
        sent: false,
        message: 'Could not read your sign-in session.',
      );
    }

    final response = await http
        .post(
          Uri.parse('$kChatFunctionsBaseUrl/notify-push'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'type': 'test'}),
        )
        .timeout(Duration(seconds: 15));

    final Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return TestPushResult(
        sent: false,
        message:
            'The server replied with an unreadable response '
            '(${response.statusCode}).',
      );
    }

    final code = body['code'] as String? ?? 'unknown';
    final reason = body['reason'] as String?;
    final devices = body['devices'];
    final fcmCode = body['fcmCode'] as String?;
    final detail = body['detail'] as String?;
    final platforms = (body['devicePlatforms'] as List?)?.join('+');

    _logOutcome(PushEventType.test, response.statusCode, code, reason);
    if (kDebugMode) {
      debugPrint(
        '[notifyPush] test -> devices=${devices is int ? devices : 0}'
        '${platforms != null ? ' platforms=$platforms' : ''}'
        '${fcmCode != null ? ' fcm=$fcmCode' : ''}'
        '${detail != null ? ' detail=$detail' : ''}',
      );
    }

    switch (code) {
      case 'sent':
        final count = body['sent'];
        return TestPushResult(
          sent: true,
          message:
              'Sent to $count device'
              '${(count is int && count == 1) ? '' : 's'}. '
              'Check this device\'s notification shade.',
        );
      case 'noDevices':
        // Step 9: says what actually has to happen, on which device. The bell
        // works regardless, so the user is not left thinking the app is broken.
        return TestPushResult(
          sent: false,
          message:
              'No device registered for this account.\n\n'
              'Turn notifications ON on this device (and on the other '
              "person's device), then try again. The in-app bell already "
              'works without push.',
        );
      case 'noTokens':
        return TestPushResult(
          sent: false,
          message: 'This device has no push token yet.',
        );
      case 'fcmRejected':
        return TestPushResult(
          sent: false,
          message:
              'Firebase rejected the push'
              '${fcmCode != null ? ' ($fcmCode)' : ''}. '
              'The device document has been cleaned up.',
        );
      case 'deviceReadFailed':
        return TestPushResult(
          sent: false,
          message:
              'Could not read this device'
              '${detail != null ? ' ($detail)' : ''}.',
        );
      case 'rateLimited':
        return TestPushResult(
          sent: false,
          message: 'Too many attempts. The test button allows 5 per hour.',
        );
      case 'missingToken':
      case 'invalidToken':
        return TestPushResult(
          sent: false,
          message: 'Your session expired. Sign in again and retry.',
        );
      default:
        return TestPushResult(
          sent: false,
          message:
              'Could not send the test'
              '${devices != null ? ' ($code)' : ''}.',
        );
    }
  } catch (_) {
    return TestPushResult(
      sent: false,
      message: 'Could not reach the server. Check your connection.',
    );
  }
}
