import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'checkout_types.dart';

/// Web checkout via Razorpay's browser SDK (Checkout.js).
///
/// `razorpay_flutter` has no web platform, so the browser path talks to
/// `window.Razorpay` directly: the script is loaded on demand, the checkout is
/// opened with the server-created order, and the `handler` / `modal.ondismiss`
/// callbacks are adapted to a single [Future].
///
/// The returned payment id and signature are NOT proof of payment — they are a
/// trigger for the backend to verify the signature against Razorpay.
String _checkoutScriptUrl =
    'https://checkout.razorpay.com/v1/checkout.js';
String _checkoutScriptMarker = 'data-razorpay-checkout';
Duration _scriptTimeout = Duration(seconds: 20);

/// The global `Razorpay` class installed by Checkout.js.
@JS('Razorpay')
extension type _Razorpay._(JSObject _) implements JSObject {
  external _Razorpay(JSObject options);
  external void open();
}

Future<CheckoutRawResult> presentCheckout(CheckoutRequest request) async {
  try {
    await _ensureCheckoutScript();
  } on Object {
    return CheckoutRawResult(
      outcome: CheckoutRawOutcome.failed,
      errorMessage:
          'Could not load the payment screen. Check your connection and try again.',
    );
  }

  final completer = Completer<CheckoutRawResult>();

  void onSuccess(JSAny? response) {
    if (completer.isCompleted) return;
    final data = response.dartify();
    final map = data is Map ? data : const <Object?, Object?>{};
    final paymentId = map['razorpay_payment_id'];
    final signature = map['razorpay_signature'];
    final orderId = map['razorpay_order_id'];

    if (paymentId is! String ||
        paymentId.isEmpty ||
        signature is! String ||
        signature.isEmpty) {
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
        orderId: orderId is String && orderId.isNotEmpty
            ? orderId
            : request.orderId,
      ),
    );
  }

  void onDismiss() {
    if (completer.isCompleted) return;
    completer.complete(
      CheckoutRawResult(
        outcome: CheckoutRawOutcome.cancelled,
        orderId: request.orderId,
      ),
    );
  }

  final prefill = <String, Object?>{
    if (request.prefillName.isNotEmpty) 'name': request.prefillName,
    if (request.prefillEmail.isNotEmpty) 'email': request.prefillEmail,
  };

  final options =
      <String, Object?>{
            'key': request.keyId,
            'amount': request.amountPaise,
            'currency': request.currency,
            'name': request.name,
            'description': request.projectTitle,
            // Binding the sheet to the server-created order is what makes the returned
            // signature verifiable against that order.
            'order_id': request.orderId,
            if (prefill.isNotEmpty) 'prefill': prefill,
            'notes': const <String, String>{'mode': 'TEST'},
            'handler': onSuccess.toJS,
            'modal': <String, Object?>{'ondismiss': onDismiss.toJS},
          }.jsify()
          as JSObject;

  try {
    _Razorpay(options).open();
  } on Object {
    return CheckoutRawResult(
      outcome: CheckoutRawOutcome.failed,
      errorMessage: 'Could not open the payment screen. Please try again.',
    );
  }

  final timer = Timer(checkoutTimeout, () {
    if (completer.isCompleted) return;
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
  }
}

/// Loads Checkout.js once and resolves when `window.Razorpay` exists.
Future<void> _ensureCheckoutScript() async {
  if (_hasRazorpayGlobal) return;
  if (web.document.querySelector('script[$_checkoutScriptMarker]') == null) {
    final completer = Completer<void>();
    final script =
        web.document.createElement('script') as web.HTMLScriptElement;
    script.src = _checkoutScriptUrl;
    script.async = true;
    script.setAttribute(_checkoutScriptMarker, 'true');
    script.onload = ((web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    script.onerror = ((web.Event _) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('checkout.js failed to load'));
      }
    }).toJS;
    web.document.head!.append(script);
    await completer.future.timeout(
      _scriptTimeout,
      onTimeout: () => throw TimeoutException('checkout.js timed out'),
    );
  }
  // The script tag may already exist from a previous attempt; wait for the
  // global regardless.
  final deadline = DateTime.now().add(_scriptTimeout);
  while (!_hasRazorpayGlobal) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Razorpay global unavailable');
    }
    await Future<void>.delayed(Duration(milliseconds: 50));
  }
}

bool get _hasRazorpayGlobal =>
    globalContext.has('Razorpay') && globalContext['Razorpay'] != null;
