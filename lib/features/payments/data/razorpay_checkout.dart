import 'checkout_presenter_stub.dart'
    if (dart.library.js_interop) 'checkout_presenter_web.dart'
    if (dart.library.io) 'checkout_presenter_io.dart';
import 'checkout_types.dart';
import 'payment_api.dart';

/// The outcome of a Razorpay checkout attempt.
///
/// The distinction that matters throughout the app: a `success` here does NOT
/// mean the project is unlocked. It means the student completed the checkout
/// and the backend has been asked to verify it. The purchase becomes usable
/// when — and only when — the backend says so.
enum CheckoutOutcome {
  /// Checkout completed and the backend confirmed the payment.
  success,

  /// The student dismissed the sheet. Not an error; nothing to report.
  cancelled,

  /// Razorpay reported a failure (declined card, bad UPI id, network, ...).
  failed,
}

/// Result of running the checkout.
class CheckoutResult {
  final CheckoutOutcome outcome;

  /// The order id the backend created. Retained so verification can be retried
  /// later, for example after the app is reopened.
  final String razorpayOrderId;

  CheckoutResult({required this.outcome, required this.razorpayOrderId});

  bool get isSuccess => outcome == CheckoutOutcome.success;
  bool get isCancelled => outcome == CheckoutOutcome.cancelled;
}

/// The TEST-mode key id, supplied at build time.
///
/// Provided as:
///   flutter run      --dart-define=RAZORPAY_KEY_ID=rzp_test_XXXXXXXX
///   flutter build apk --dart-define=RAZORPAY_KEY_ID=rzp_test_XXXXXXXX
///
/// Nothing is committed to the repository. The key id is not a secret, but
/// keeping it out of source means there is exactly one place to change it and no
/// chance of a live key being pasted into a tracked file.
String _razorpayKeyIdFromBuild = String.fromEnvironment(
  'RAZORPAY_KEY_ID',
);

/// The key id to use for checkout.
///
/// Prefers the value the BACKEND returns, because the backend holds the
/// credentials and is therefore the authority on which key the app should use.
/// The `--dart-define` value is the fallback.
String resolveKeyId(String fromBackend) {
  if (fromBackend.isNotEmpty) return fromBackend;
  return _razorpayKeyIdFromBuild;
}

/// True when a key id is available at build time.
bool get hasConfiguredRazorpayKey => _razorpayKeyIdFromBuild.isNotEmpty;

/// Runs the Razorpay TEST checkout and then asks the backend to verify it.
///
/// Flow:
///   1. The BACKEND creates the order, from the server-side project price.
///   2. Razorpay's sheet is presented. The implementation is chosen at compile
///      time: the `razorpay_flutter` plugin on Android/iOS, and Checkout.js on
///      web (the plugin has no web platform).
///   3. Whatever the sheet reports is sent to the backend for verification.
///   4. The backend re-checks the signature AND re-fetches the payment from
///      Razorpay before the purchase is marked verified.
///
/// The client is never in a position to declare step 4 successful on its own.
Future<CheckoutResult> runCheckout({required RazorpayOrder order}) async {
  final keyId = resolveKeyId(order.keyId);
  if (keyId.isEmpty) {
    throw PaymentException(
      'Payments are not configured in this build.',
      retryable: false,
    );
  }

  final raw = await presentCheckout(
    CheckoutRequest(
      keyId: keyId,
      amountPaise: order.amountPaise,
      currency: order.currency,
      orderId: order.orderId,
      name: 'Student Project',
      projectTitle: order.projectTitle,
      prefillName: order.prefillName,
      prefillEmail: order.prefillEmail,
    ),
  );

  final orderId = raw.orderId ?? order.orderId;

  switch (raw.outcome) {
    case CheckoutRawOutcome.cancelled:
      return CheckoutResult(
        outcome: CheckoutOutcome.cancelled,
        razorpayOrderId: orderId,
      );
    case CheckoutRawOutcome.failed:
      throw PaymentException(
        raw.errorMessage ?? 'The payment did not go through. Please try again.',
      );
    case CheckoutRawOutcome.success:
      // The Razorpay result is NOT proof of payment. It is a trigger for the
      // backend to check for itself. If verification fails, the purchase stays
      // pending and the webhook can still complete it later.
      final verified = await verifyPayment(
        razorpayOrderId: orderId,
        razorpayPaymentId: raw.paymentId!,
        razorpaySignature: raw.signature!,
      );
      if (!verified) {
        throw PaymentException(
          'Payment could not be verified. Please try again.',
        );
      }
      return CheckoutResult(
        outcome: CheckoutOutcome.success,
        razorpayOrderId: orderId,
      );
  }
}
