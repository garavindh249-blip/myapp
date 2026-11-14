import 'dart:async';

import 'package:razorpay_flutter/razorpay_flutter.dart';

import 'checkout_types.dart';

/// Native (Android/iOS) checkout via the `razorpay_flutter` plugin.
///
/// The plugin exposes results through two event callbacks rather than a future,
/// so they are adapted to a single [Future] here. `rawMap: true` delivers the
/// native response as a plain map whose key names are exactly the ones the
/// backend's verification endpoint expects.
Future<CheckoutRawResult> presentCheckout(CheckoutRequest request) async {
  final razorpay = Razorpay();
  final completer = Completer<CheckoutRawResult>();

  void onSuccess(dynamic raw) {
    if (completer.isCompleted) return;
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final paymentId = data['razorpay_payment_id'] as String?;
    final signature = data['razorpay_signature'] as String?;
    final orderId = data['razorpay_order_id'] as String? ?? request.orderId;

    if (paymentId == null ||
        paymentId.isEmpty ||
        signature == null ||
        signature.isEmpty) {
      // A success event with no signature cannot be verified server-side, so it
      // must not be treated as a payment.
      completer.complete(
        CheckoutRawResult(
          outcome: CheckoutRawOutcome.failed,
          errorMessage:
              'The payment response was incomplete. Please try again.',
        ),
      );
      return;
    }

    completer.complete(
      CheckoutRawResult(
        outcome: CheckoutRawOutcome.success,
        paymentId: paymentId,
        signature: signature,
        orderId: orderId,
      ),
    );
  }

  void onFailure(dynamic raw) {
    if (completer.isCompleted) return;
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    if (data['code'] == Razorpay.PAYMENT_CANCELLED) {
      completer.complete(
        CheckoutRawResult(
          outcome: CheckoutRawOutcome.cancelled,
          orderId: request.orderId,
        ),
      );
      return;
    }
    completer.complete(
      CheckoutRawResult(
        outcome: CheckoutRawOutcome.failed,
        errorMessage: 'The payment did not go through. Please try again.',
      ),
    );
  }

  razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, onSuccess, rawMap: true);
  razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, onFailure, rawMap: true);

  try {
    razorpay.open({
      'key': request.keyId,
      'amount': request.amountPaise,
      'currency': request.currency,
      'name': request.name,
      'description': request.projectTitle,
      // Binding the sheet to the server-created order is what makes the returned
      // signature verifiable against that order.
      'order_id': request.orderId,
      if (request.prefillName.isNotEmpty) 'prefill_name': request.prefillName,
      if (request.prefillEmail.isNotEmpty)
        'prefill_email': request.prefillEmail,
      // Surfaced in the sheet so it is obvious no real money is involved.
      'notes': const <String, String>{'mode': 'TEST'},
    });
  } on Object {
    razorpay.clear();
    return CheckoutRawResult(
      outcome: CheckoutRawOutcome.failed,
      errorMessage: 'Could not open the payment screen. Please try again.',
    );
  }

  final timer = Timer(checkoutTimeout, () {
    if (completer.isCompleted) return;
    // No event at all means the sheet was dismissed. Not an error.
    completer.complete(
      CheckoutRawResult(
        outcome: CheckoutRawOutcome.cancelled,
        orderId: request.orderId,
      ),
    );
  });

  try {
    return await completer.future;
  } finally {
    timer.cancel();
    // The plugin keeps a global event emitter alive; leaving listeners attached
    // would re-fire the handlers on the NEXT checkout in this process.
    razorpay.clear();
  }
}
