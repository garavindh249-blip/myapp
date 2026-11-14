/// Platform-neutral request/result types shared by the native (razorpay_flutter)
/// and web (Checkout.js) checkout implementations.
///
/// The public API in `razorpay_checkout.dart` selects an implementation at
/// compile time via a conditional import, so this file must not depend on any
/// platform library.
library;

/// How long to wait for a checkout event before treating the sheet as dismissed.
///
/// A dismissal can arrive with no event at all on some Android versions and in
/// some browsers (a closed tab / blocked modal), so the flow cannot wait
/// forever; without this a student could be left staring at a spinner they
/// cannot dismiss.
Duration checkoutTimeout = Duration(minutes: 5);

/// Everything the checkout sheet needs. The amount always comes from the
/// backend-created order, never from the client.
class CheckoutRequest {
  /// Razorpay key id. The backend returns it; the build-time value is a fallback.
  final String keyId;

  /// Amount in the smallest currency unit (paise).
  final int amountPaise;

  /// ISO currency code, e.g. `INR`.
  final String currency;

  /// The server-created Razorpay order id.
  final String orderId;

  /// Display name for the sheet.
  final String name;

  /// Project title, shown as the sheet description.
  final String projectTitle;

  final String prefillName;
  final String prefillEmail;

  CheckoutRequest({
    required this.keyId,
    required this.amountPaise,
    required this.currency,
    required this.orderId,
    required this.name,
    required this.projectTitle,
    required this.prefillName,
    required this.prefillEmail,
  });
}

/// The raw result of presenting the sheet, before server-side verification.
enum CheckoutRawOutcome {
  /// The student finished the sheet; the response carries the payment id and
  /// signature that the backend must still verify.
  success,

  /// The student dismissed the sheet. Not an error.
  cancelled,

  /// The sheet could not be shown, or Razorpay reported a failure.
  failed,
}

/// Raw checkout outcome. See [CheckoutRawOutcome].
class CheckoutRawResult {
  final CheckoutRawOutcome outcome;

  /// Present only for [CheckoutRawOutcome.success].
  final String? paymentId;

  /// Present only for [CheckoutRawOutcome.success].
  final String? signature;

  /// The order id the checkout reported, when known.
  final String? orderId;

  /// Present only for [CheckoutRawOutcome.failed]; safe to display.
  final String? errorMessage;

  CheckoutRawResult({
    required this.outcome,
    this.paymentId,
    this.signature,
    this.orderId,
    this.errorMessage,
  });
}
