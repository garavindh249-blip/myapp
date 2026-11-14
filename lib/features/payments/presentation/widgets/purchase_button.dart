import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../project_download_action.dart';
import '../purchase_success_dialog.dart';
import '../../data/payment_api.dart' show PurchaseStatus;
import '../../providers/payment_providers.dart';


/// One shared handler for every Buy button in the app.
///
/// The old behaviour (calling [openProjectChat] with [ProjectChatIntent.buy] and
/// falling through to the chat screen) is gone. Tapping Buy now runs the real
/// payment flow:
///
///   1. Guard against repeated clicks.
///   2. Check Firebase authentication.
///   3. Check whether the project is already purchased (server-trusted).
///   4. Send the project id to the backend; the SERVER creates the Razorpay
///      order from the authoritative project price. The client never sends an
///      amount.
///   5. Present Razorpay's TEST checkout immediately.
///   6. On a completed checkout, send the order id, payment id and signature to
///      the backend for secure verification.
///   7. Only after the backend confirms does the project become owned.
///   8. Show the Congratulations dialog, then the Download Project button.
///
/// Chat / Message is unaffected: those buttons still call [openProjectChat].
class PurchaseButton extends ConsumerStatefulWidget {
  final String projectId;
  final String projectTitle;
  final String? amountLabel;
  final bool isDisabled;

  PurchaseButton({
    super.key,
    required this.projectId,
    required this.projectTitle,
    this.amountLabel,
    this.isDisabled = false,
  });

  @override
  ConsumerState<PurchaseButton> createState() => _PurchaseButtonState();
}

class _PurchaseButtonState extends ConsumerState<PurchaseButton> {
  /// Guards against two simultaneously pressed buttons producing two orders.
  static final Object _lock = Object();

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(payToClaimControllerProvider(widget.projectId));
    final statusAsync = ref.watch(purchaseStatusProvider(widget.projectId));

    final ownedOnServer = statusAsync.valueOrNull?.verified ?? false;

    // When the backend already knows the student owns the project, do not show
    // the pay button at all. The download action is shown instead.
    if (ownedOnServer) {
      return _DownloadOrShare(projectId: widget.projectId, projectTitle: widget.projectTitle);
    }

    // The controller is a ChangeNotifier behind a plain Provider, so
    // ref.watch alone never rebuilds on its notifyListeners(). AnimatedBuilder
    // makes the busy spinner / re-enable actually happen.
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => _buildButton(controller, statusAsync),
    );
  }

  Widget _buildButton(
    PayToClaimController controller,
    AsyncValue<PurchaseStatus> statusAsync,
  ) {
    // All three states occupy the same 48dp × full-width slot so the sticky bar
    // never jumps between "checking…", "Pay to Claim" and disabled.
    final shell = SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton.icon(
        onPressed: null,
        icon: Icon(Icons.lock_open, size: 20),
        label: Container(),
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
          padding: EdgeInsets.zero,
        ),
      ),
    );

    if (controller.isBusy) {
      return shell;
    } else if (statusAsync.isLoading) {
      return shell;
    } else {
      return _PayButton(
        onPressed: widget.isDisabled ? null : _startPurchase,
      );
    }
  }

  /// The first step of the real purchase flow.
  ///
  /// All failures are handled here and mapped to a user-visible message. No
  /// Flutter error is thrown across the payout boundary.
  Future<void> _startPurchase() async {
    debugPrint('[BUY] tap received projectId=${widget.projectId}');
    // Re-check on this frame in case something else just completed payment.
    final statusAsync = ref.read(purchaseStatusProvider(widget.projectId));
    if (statusAsync.valueOrNull?.verified ?? false) return;

    final controller = ref.read(payToClaimControllerProvider(widget.projectId));
    final outcome = await controller.claim(widget.projectId);
    debugPrint(
      '[BUY] claim finished state=${outcome.state} message="${outcome.message}"',
    );

    if (!mounted) return;

    switch (outcome.state) {
      case PayState.verified:
        // The ONLY path to the success dialog, and it is reached only when the
        // backend confirmed the payment.
        await PurchaseSuccessDialog.show(
          context,
          projectId: widget.projectId,
          projectTitle: widget.projectTitle,
          amountLabel: widget.amountLabel,
        );
        // Make the card re-check and settle on the download actions.
        ref.invalidate(purchaseStatusProvider(widget.projectId));
      case PayState.cancelled:
        // Deliberately silent. Dismissing a payment sheet is a normal thing to
        // do and must not be dressed up as an error.
        break;
      default:
        // The controller already mapped failures to a message.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(outcome.message)),
        );
    }
  }
}

/// The "Pay to Claim" button.
class _PayButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const _PayButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(Icons.lock_open, size: 20),
        label: Text('Pay to Claim'),
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}

/// The current state of an owned project: "Download Project", then Share + Open
/// once the archive is saved. The download is always authorised by the backend.
class _DownloadOrShare extends ConsumerWidget {
  final String projectId;
  final String projectTitle;

  const _DownloadOrShare({required this.projectId, required this.projectTitle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(payToClaimControllerProvider(projectId));
    final statusAsync = ref.watch(purchaseStatusProvider(projectId));
    final ownedOnServer = statusAsync.valueOrNull?.verified ?? false;

    // The "checking" state is never visible for an owned project: the account
    // either owns it or it does not, so there is no spinny placeholder to sell.
    if (ownedOnServer || controller.state == PayState.verified) {
      return ProjectDownloadAction(
        projectId: projectId,
        projectTitle: projectTitle,
      );
    }

    return const _PayButton(onPressed: null);
  }
}
