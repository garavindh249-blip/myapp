import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../services/rating_service.dart';

import '../data/download_store.dart';
import '../data/payment_api.dart';
import '../data/project_download_service.dart';
import '../data/razorpay_checkout.dart';

/// Where a Pay to Claim attempt currently is.
///
/// Modelled as an explicit state rather than a bool, because the difference
/// between "working", "cancelled", "payment fine but unconfirmed" and "failed"
/// drives completely different UI, and collapsing them into a spinner is how an
/// app ends up telling a student their payment succeeded when it did not.
enum PayState {
  /// Nothing in progress.
  idle,

  /// Creating the order or showing the checkout sheet.
  starting,

  /// A payment completed and the backend is being asked to confirm it.
  verifying,

  /// The backend confirmed the payment and the project is unlocked.
  verified,

  /// The student dismissed the checkout. Not an error.
  cancelled,

  /// Something failed. [lastMessage] explains it.
  failed,
}

/// The result of a Pay to Claim run, for the caller to render.
class PayOutcome {
  final PayState state;
  final String message;
  final bool canRetry;

  PayOutcome({
    required this.state,
    this.message = '',
    this.canRetry = false,
  });
}

/// Drives one Pay to Claim interaction.
///
/// Why this is a plain class rather than a Riverpod `Notifier`: the interaction
/// is scoped to a single screen and a single project, and the same instance is
/// handed to the button and the dialog. A `ChangeNotifier` keeps the busy
/// flag, the guard against double-taps and the verification step in one place
/// so they cannot drift apart.
class PayToClaimController extends ChangeNotifier {
  PayState _state = PayState.idle;
  String _message = '';

  PayState get state => _state;
  String get message => _message;
  bool get isBusy =>
      _state == PayState.starting || _state == PayState.verifying;

  /// Guards against a double-tap creating two orders.
  ///
  /// The backend also refuses to mint a second order while one is pending, but
  /// the user should not see a spinner appear twice, and a rapid tap should be
  /// a no-op rather than a race.
  bool _inFlight = false;

  void reset() {
    _state = PayState.idle;
    _message = '';
    notifyListeners();
  }

  /// Runs the full Pay -> Checkout -> Verify sequence for [projectId].
  ///
  /// Returns the terminal state so a caller can decide what to render. Throws
  /// nothing: every failure is mapped to [PayState.failed] with a message that
  /// is safe to display.
  Future<PayOutcome> claim(String projectId) async {
    if (_inFlight) {
      return PayOutcome(
        state: PayState.cancelled,
        message: 'A payment is already in progress.',
      );
    }

    _inFlight = true;
    _set(PayState.starting, '');

    try {
      // Step 1: the SERVER creates the order from the project price. The client
      // sends only a project id, so the amount cannot be influenced here.
      debugPrint('[BUY] creating order for $projectId');
      final order = await createRazorpayOrder(projectId);
      debugPrint(
        '[BUY] order ok id=${order.orderId} amountPaise=${order.amountPaise} '
        'keyIdFromBackend=${order.keyId.isNotEmpty} '
        'keyIdFromBuild=$hasConfiguredRazorpayKey',
      );

      // Step 2: present Razorpay's TEST sheet.
      _set(PayState.starting, '');
      final result = await runCheckout(order: order);
      debugPrint('[BUY] checkout outcome=${result.outcome}');

      if (result.outcome == CheckoutOutcome.cancelled) {
        // A dismissal is not a failure and must not be styled as one. The
        // pending order is left alone so the student can resume it.
        return _finish(
          PayOutcome(
            state: PayState.cancelled,
            message: 'Payment cancelled.',
          ),
        );
      }

      if (result.outcome == CheckoutOutcome.failed) {
        return _finish(
          PayOutcome(
            state: PayState.failed,
            message: 'The payment did not go through. Please try again.',
            canRetry: true,
          ),
        );
      }

      // Step 3: `runCheckout` only returns success after the BACKEND verified
      // the payment. Reaching here means the purchase really is fulfilled.
      final outcome = _finish(PayOutcome(state: PayState.verified));
      
      // CHANGED (Step 24): Record rating eligibility after verified purchase.
      // This runs after the terminal verified state is confirmed.
      RatingService.recordPurchaseEligibility(projectId);
      
      return outcome;
    } on PaymentException catch (error) {
      debugPrint('[BUY] PaymentException: ${error.message}');
      return _finish(
        PayOutcome(
          state: PayState.failed,
          message: error.message,
          canRetry: error.retryable,
        ),
      );
    } on Object catch (error) {
      // Defensive: an unexpected error must still leave the UI in a defined
      // state rather than spinning forever.
      debugPrint('PayToClaimController unexpected error: $error');
      return _finish(
        PayOutcome(
          state: PayState.failed,
          message: 'Something went wrong. Please try again.',
          canRetry: true,
        ),
      );
    } finally {
      _inFlight = false;
    }
  }

  /// Re-checks a purchase that may have been completed by the webhook while the
  /// app was closed.
  Future<PayOutcome> recheck(String projectId) async {
    if (_inFlight) {
      return PayOutcome(state: PayState.cancelled);
    }
    _inFlight = true;
    _set(PayState.verifying, '');

    try {
      final status = await fetchPurchaseStatus(projectId);
      if (status.verified) {
        return _finish(PayOutcome(state: PayState.verified));
      }
      return _finish(
        PayOutcome(
          state: PayState.failed,
          message: status.isPending
              ? 'Your payment is still being confirmed. Try again in a moment.'
              : 'This project has not been paid for yet.',
          canRetry: true,
        ),
      );
    } on PaymentException catch (error) {
      return _finish(
        PayOutcome(
          state: PayState.failed,
          message: error.message,
          canRetry: error.retryable,
        ),
      );
    } finally {
      _inFlight = false;
    }
  }

  void _set(PayState next, String message) {
    _state = next;
    _message = message;
    notifyListeners();
  }

  PayOutcome _finish(PayOutcome outcome) {
    _state = outcome.state;
    _message = outcome.message;
    notifyListeners();
    return outcome;
  }
}

/// A [PayToClaimController] scoped to one project.
///
/// `autoDispose` is deliberate: a controller holds a busy flag and a message
/// for ONE project, and keeping it alive after the screen is gone would leak
/// state across two different projects. The controller is a `ChangeNotifier`,
/// so it must be disposed when the provider goes away or Flutter will report a
/// leaked listener.
final payToClaimControllerProvider = Provider.autoDispose
    .family<PayToClaimController, String>((ref, projectId) {
      final controller = PayToClaimController();
      ref.onDispose(controller.dispose);
      return controller;
    });

/// Purchase status for a project, refreshed on demand.
///
/// NOT a stream and NOT a Firestore watcher: `purchases` is server-write-only,
/// so the client cannot subscribe to it with the security rules in place. The
/// status is fetched from the backend, which is also what makes it trustworthy.
final purchaseStatusProvider = FutureProvider.autoDispose
    .family<PurchaseStatus, String>((ref, projectId) {
      // Hard ceiling so a hung request can never leave the button on its
      // "checking" spinner forever; a timeout becomes AsyncError -> Pay shown.
      return fetchPurchaseStatus(projectId).timeout(Duration(seconds: 20));
    });

/// Local, device-only record of archives this device has saved.
///
/// UI STATE ONLY. See [DownloadRecord]: it decides whether the card offers
/// "Download Project" or "Share / Open", and is never used to decide whether a
/// project is paid for.
final downloadStoreProvider = Provider<DownloadStore>(
  (ref) => DownloadStore(),
);

/// The signed-in uid used to scope [downloadStoreProvider].
///
/// Read directly from Firebase Auth rather than watched as a stream: the
/// download action only needs the current user at the moment it mounts, and the
/// screens that host it are already behind the router's auth guard.
final downloadUserIdProvider = Provider<String?>((ref) {
  return FirebaseAuth.instance.currentUser?.uid;
});

/// Checks whether a previously downloaded archive is still on disk.
///
/// A provider purely so widget tests can answer without real filesystem I/O;
/// production always uses [projectFileExists]. The check exists because a local
/// record can outlive the file (the student cleared app storage), and offering
/// to share a file that is gone would fail confusingly.
final projectFileExistsProvider = Provider<Future<bool> Function(String)>(
  (ref) => projectFileExists,
);
