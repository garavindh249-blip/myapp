import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

/// Base URL of the Supabase Edge Functions used by the chat and media stack.
String kChatFunctionsBaseUrl =
    'https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1';

String kFunctionsBaseUrl = kChatFunctionsBaseUrl;

/// Raised when a payment or purchase operation fails.
class PaymentException implements Exception {
  final String message;
  final bool retryable;

  PaymentException(this.message, {this.retryable = true});

  @override
  String toString() => message;
}

/// A fresh Firebase ID token for the signed-in student, or empty when signed
/// out.
///
/// THE TIMEOUT IS LOAD-BEARING. `getIdToken()` normally completes in a few
/// milliseconds from the SDK's cache, but when the cached token has expired it
/// has to round-trip to Firebase Auth. On a flaky connection that round trip
/// can stall indefinitely — and every downstream call in this file awaits this
/// function before doing anything else. A stalled token therefore froze the
/// whole purchase flow, most visibly the `PayToClaimButton`, which stayed stuck
/// on its "Checking purchase..." placeholder forever.
///
/// Five seconds is long enough that a slow-but-working network still succeeds,
/// short enough that a genuinely stuck one fails fast enough for the caller to
/// fall back to an error state (which the UI treats as "not owned → show Pay").
Future<String> paymentIdToken() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return '';
  try {
    final token = await user.getIdToken().timeout(Duration(seconds: 5));
    return token ?? '';
  } catch (e) {
    debugPrint('[paymentIdToken] getIdToken() failed.');
    return '';
  }
}

Map<String, String> _authHeaders(
  String token, {
  String accept = 'application/json',
}) {
  return {'Authorization': 'Bearer $token', 'Accept': accept};
}

String _requireToken(String token) {
  if (token.isEmpty) {
    throw PaymentException('You need to sign in again.', retryable: false);
  }
  return token;
}

class PaymentCancelled implements Exception {
  PaymentCancelled();
}

class RazorpayOrder {
  final String orderId;
  final int amountPaise;
  final String currency;
  final String projectId;
  final String projectTitle;
  final String keyId;
  final String prefillName;
  final String prefillEmail;

  RazorpayOrder({
    required this.orderId,
    required this.amountPaise,
    required this.currency,
    required this.projectId,
    required this.projectTitle,
    required this.keyId,
    required this.prefillName,
    required this.prefillEmail,
  });

  factory RazorpayOrder.fromJson(Map<String, dynamic> json) {
    final orderId = json['orderId'];
    final amount = json['amountPaise'];
    // The key id is resolved at checkout time, so an empty keyId here does not
    // invalidate the order: [resolveKeyId] falls back to the build-time key.
    //
    // Fix for the task: never fail parsing because the backend returned an
    // empty key id and then refused the whole order.
    final keyId = json['keyId'];
    if (orderId is! String || orderId.isEmpty) {
      throw PaymentException('Could not start the payment. Please try again.');
    }
    if (amount is! num) {
      throw PaymentException('Could not start the payment. Please try again.');
    }
    return RazorpayOrder(
      orderId: orderId,
      amountPaise: amount.toInt(),
      currency: (json['currency'] as String?) ?? 'INR',
      projectId: (json['projectId'] as String?) ?? '',
      projectTitle: (json['projectTitle'] as String?) ?? '',
      keyId: keyId is String ? keyId : '',
      prefillName: (json['prefillName'] as String?) ?? '',
      prefillEmail: (json['prefillEmail'] as String?) ?? '',
    );
  }
}

class PurchaseStatus {
  final String status;
  final bool verified;
  final String projectId;
  final String projectTitle;
  final int? amountPaise;
  final String? failureReason;
  final bool hasArchive;

  const PurchaseStatus({
    required this.status,
    required this.verified,
    required this.projectId,
    this.projectTitle = '',
    this.amountPaise,
    this.failureReason,
    this.hasArchive = false,
  });

  const PurchaseStatus.none(this.projectId)
    : status = 'none',
      verified = false,
      projectTitle = '',
      amountPaise = null,
      failureReason = null,
      hasArchive = false;

  bool get isPending => status == 'pending';

  factory PurchaseStatus.fromJson(Map<String, dynamic> json) {
    return PurchaseStatus(
      status: (json['status'] as String?) ?? 'none',
      verified: json['verified'] == true,
      projectId: (json['projectId'] as String?) ?? '',
      projectTitle: (json['projectTitle'] as String?) ?? '',
      amountPaise: (json['amountPaise'] as num?)?.toInt(),
      failureReason: json['failureReason'] as String?,
      hasArchive: json['hasArchive'] == true,
    );
  }
}

Future<RazorpayOrder> createRazorpayOrder(String projectId) async {
  final token = _requireToken(await paymentIdToken());

  late final http.Response response;
  try {
    response = await http
        .post(
          Uri.parse('$kChatFunctionsBaseUrl/razorpay-create-order'),
          headers: _authHeaders(token),
          body: '{"projectId": ${_jsonString(projectId)}}',
        )
        .timeout(Duration(seconds: 20));
  } on Exception {
    throw PaymentException(
      'Could not reach the server. Check your connection and try again.',
    );
  }

  final body = _decode(response);

  debugPrint('[BUY] create-order status=${response.statusCode}');

  if (response.statusCode == 200) {
    if (body['alreadyOwned'] == true) {
      throw PaymentException('You already own this project.', retryable: false);
    }
    return RazorpayOrder.fromJson(body);
  }

  if (response.statusCode == 409 ||
      response.statusCode == 404 ||
      response.statusCode == 403) {
    throw PaymentException(
      (body['error'] as String?) ?? 'This project cannot be purchased.',
      retryable: false,
    );
  }
  if (response.statusCode == 401) {
    throw PaymentException('You need to sign in again.', retryable: false);
  }
  throw PaymentException('Could not start the payment. Please try again.');
}

Future<bool> verifyPayment({
  required String razorpayOrderId,
  required String razorpayPaymentId,
  required String razorpaySignature,
}) async {
  final token = _requireToken(await paymentIdToken());

  late final http.Response response;
  try {
    response = await http
        .post(
          Uri.parse('$kChatFunctionsBaseUrl/razorpay-verify-payment'),
          headers: _authHeaders(token),
          body:
              '{"razorpayOrderId": ${_jsonString(razorpayOrderId)}, '
              '"razorpayPaymentId": ${_jsonString(razorpayPaymentId)}, '
              '"razorpaySignature": ${_jsonString(razorpaySignature)}}',
        )
        .timeout(Duration(seconds: 25));
  } on Exception {
    throw PaymentException(
      'Could not reach the server. Check your connection and try again.',
    );
  }

  final body = _decode(response);

  if (response.statusCode == 200) {
    return body['verified'] == true;
  }
  if (response.statusCode == 202) {
    throw PaymentException(
      'Your payment is still being confirmed. This can take a moment.',
    );
  }
  if (response.statusCode == 401) {
    throw PaymentException('You need to sign in again.', retryable: false);
  }
  throw PaymentException('Payment could not be verified. Please try again.');
}

/// Reads the authoritative purchase state for [projectId].
///
/// The early-return on empty token below makes this fail FAST rather than
/// hanging on a token fetch: when [paymentIdToken] times out it returns '',
/// which becomes a synchronous [PaymentException] here, which the caller's
/// provider surfaces as `AsyncError`, which the Pay button treats as "not
/// owned → show Pay to Claim". Without that chain, a stuck token would leave
/// the button permanently in its checking state.
Future<PurchaseStatus> fetchPurchaseStatus(String projectId) async {
  final token = _requireToken(await paymentIdToken());

  try {
    final response = await http
        .get(
          Uri.parse(
            '$kChatFunctionsBaseUrl/purchase-status'
            '?projectId=${Uri.encodeQueryComponent(projectId)}',
          ),
          headers: _authHeaders(token),
        )
        .timeout(Duration(seconds: 15));

    if (response.statusCode == 200) {
      return PurchaseStatus.fromJson(_decode(response));
    }
    if (response.statusCode == 401) {
      throw PaymentException('You need to sign in again.', retryable: false);
    }
  } on PaymentException {
    rethrow;
  } on Exception {
    throw PaymentException(
      'Could not check the payment status. Check your connection.',
    );
  }

  return PurchaseStatus.none(projectId);
}

/// Tells the backend to create the automatic reply for a project enquiry.
///
/// This is the piece that creates the system message the Pay button lives
/// inside. If it fails, the chat shows the student's project message but no
/// Pay card — which is the "button does not appear" symptom.
///
/// TWO FAILURE MODES ARE ADDRESSED HERE:
///
///   1. The token fetch can return '' after the 5s timeout added to
///      [paymentIdToken]. Previously that silently aborted the request, so
///      the auto-reply was never created. Now the token is retried once with
///      a 1s gap.
///
///   2. A 5xx from the backend, or a network exception, previously only
///      logged. Now a single retry after 1s is attempted; if it still fails,
///      the log line is prefixed FATAL so the failure is unmistakable. A 4xx
///      is NOT retried — it is a client error and retrying would burn the
///      same error.
///
/// The request is idempotent by design: `messageId` is `buy_<projectId>` on
/// the caller's side, and the backend collapses duplicate requests to the
/// same id. Retrying on this side cannot produce a second card.
Future<void> requestAutoReply({
  required String chatId,
  required String messageId,
  required String projectId,
}) async {
  // Token, with one retry.
  var token = await paymentIdToken();
  if (token.isEmpty) {
    debugPrint(
      '[requestAutoReply] No auth token, retrying in 1s before giving up',
    );
    await Future<void>.delayed(Duration(seconds: 1));
    token = await paymentIdToken();
  }
  if (token.isEmpty) {
    debugPrint(
      '[requestAutoReply] FATAL: no auth token after retry — '
      'the automatic reply will NOT be created and the Pay button will not '
      'appear in the chat.',
    );
    return;
  }

  // The HTTP request, with one retry on 5xx / network error.
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      debugPrint(
        '[requestAutoReply] attempt=${attempt + 1} '
        'chatId=$chatId messageId=$messageId projectId=$projectId',
      );
      final response = await http
          .post(
            Uri.parse('$kChatFunctionsBaseUrl/project-auto-reply'),
            headers: _authHeaders(token),
            body:
                '{"chatId": ${_jsonString(chatId)}, '
                '"messageId": ${_jsonString(messageId)}, '
                '"projectId": ${_jsonString(projectId)}}',
          )
          .timeout(Duration(seconds: 15));

      debugPrint('[requestAutoReply] Response status: ${response.statusCode}');

      if (response.statusCode == 200) {
        return; // Success — nothing more to do.
      }

      if (response.statusCode < 500) {
        // 4xx: a client error. Retrying would produce the same answer.
        debugPrint(
          '[requestAutoReply] FATAL: client error ${response.statusCode} — '
          'the automatic reply was NOT created. Check that the project '
          'exists, the caller owns no existing purchase, and the messageId '
          'format is accepted by the backend.',
        );
        return;
      }

      debugPrint(
        '[requestAutoReply] Server error ${response.statusCode} on '
        'attempt ${attempt + 1}',
      );
    } on Exception catch (e) {
      debugPrint(
        '[requestAutoReply] Exception on attempt ${attempt + 1}: ${e.runtimeType}',
      );
    }

    if (attempt == 0) {
      await Future<void>.delayed(Duration(seconds: 1));
    }
  }

  debugPrint(
    '[requestAutoReply] FATAL: all retries failed — '
    'the automatic reply will NOT be created and the Pay button will not '
    'appear in the chat.',
  );
}

/// Downloads a purchased project archive as ZIP bytes.
///
/// The server independently verifies that the caller owns a verified purchase
/// for this project, so reaching this function is not sufficient on its own.
Future<Uint8List> downloadProjectArchive(
  String projectId, {
  void Function(double fraction)? onProgress,
}) async {
  final token = _requireToken(await paymentIdToken());

  try {
    final request = http.Request(
      'GET',
      Uri.parse(
        '$kChatFunctionsBaseUrl/project-download'
        '?projectId=${Uri.encodeQueryComponent(projectId)}',
      ),
    )..headers.addAll(_authHeaders(token, accept: 'application/zip'));

    final streamed = await request.send().timeout(Duration(seconds: 30));

    if (streamed.statusCode != 200) {
      final response = await http.Response.fromStream(streamed);
      final body = _decode(response);
      if (streamed.statusCode == 403) {
        throw PaymentException(
          (body['error'] as String?) ?? 'You have not purchased this project.',
          retryable: false,
        );
      }
      throw PaymentException('Could not download this project.');
    }

    final total = streamed.contentLength ?? -1;
    final chunks = <List<int>>[];
    var received = 0;

    await for (final chunk in streamed.stream) {
      chunks.add(chunk);
      received += chunk.length;
      if (onProgress != null && total > 0) {
        onProgress((received / total).clamp(0.0, 1.0));
      }
    }

    final bytes = Uint8List.fromList(chunks.expand((c) => c).toList());

    if (total > 0 && bytes.length != total) {
      throw PaymentException('The download was interrupted. Please try again.');
    }
    if (bytes.isEmpty) {
      throw PaymentException('The download was interrupted. Please try again.');
    }

    return bytes;
  } on PaymentException {
    rethrow;
  } on Exception {
    throw PaymentException(
      'Could not download this project. Check your connection.',
    );
  }
}

Map<String, dynamic> _decode(http.Response response) {
  if (response.bodyBytes.isEmpty) return const <String, dynamic>{};
  try {
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  } on FormatException {
    return <String, dynamic>{};
  }
}

String _jsonString(String value) => jsonEncode(value);
