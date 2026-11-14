import 'checkout_types.dart';

/// Fallback used when neither `dart:io` nor `dart:js_interop` is available.
///
/// This platform has no checkout implementation, so presenting one is reported
/// as a clean failure instead of an unhandled error.
Future<CheckoutRawResult> presentCheckout(CheckoutRequest request) async {
  return CheckoutRawResult(
    outcome: CheckoutRawOutcome.failed,
    errorMessage: 'Payments are not supported on this platform.',
  );
}
