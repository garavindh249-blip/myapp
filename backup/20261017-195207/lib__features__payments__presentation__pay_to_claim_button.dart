import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../providers/payment_providers.dart';
import 'project_download_action.dart';
import 'purchase_success_dialog.dart';

/// The action shown beneath the automatic reply.
///
/// Four states, and the difference matters:
///
///   * checking  — the server-side purchase status is still loading, so a quiet
///                 placeholder is shown rather than flashing "Pay to Claim" at
///                 someone who already owns the project.
///   * idle/busy — "Pay to Claim".
///   * failed    — an inline failure notice with a retry.
///   * verified  — "Download Project", then Share + Open once the ZIP is saved.
///
/// VERIFIED COMES FROM THE SERVER. The controller's own `verified` state is only
/// reached after `razorpay-verify-payment` confirmed the payment, and the
/// additional [purchaseStatusProvider] check is what makes an ALREADY-PAID
/// project show the download actions on a later visit instead of asking the
/// student to pay again.
///
/// The download half lives in [ProjectDownloadAction], shared verbatim with the
/// My Purchases screen so both offer the same authorised action.
class PayToClaimButton extends ConsumerWidget {
  final String projectId;
  final String projectTitle;
  final String? amountLabel;
  final VoidCallback? onDownloaded;

  const PayToClaimButton({
    super.key,
    required this.projectId,
    required this.projectTitle,
    this.amountLabel,
    this.onDownloaded,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(payToClaimControllerProvider(projectId));
    final statusAsync = ref.watch(purchaseStatusProvider(projectId));
    final ownedOnServer = statusAsync.valueOrNull?.verified ?? false;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (ownedOnServer || controller.state == PayState.verified) {
          return ProjectDownloadAction(
            projectId: projectId,
            projectTitle: projectTitle,
            onDownloaded: onDownloaded,
          );
        }

        // Still asking the backend whether this is already owned. Show a
        // neutral "checking" state rather than "Pay to Claim".
        if (statusAsync.isLoading && controller.state == PayState.idle) {
          return const _CheckingPurchase();
        }

        return switch (controller.state) {
          PayState.failed when controller.message.isNotEmpty => _FailureNotice(
            message: controller.message,
            onRetry: () => _start(context, ref, controller),
          ),
          PayState.cancelled => _PayButton(
            busy: false,
            onPressed: () => _start(context, ref, controller),
          ),
          _ => _PayButton(
            busy: controller.isBusy,
            onPressed: controller.isBusy
                ? null
                : () => _start(context, ref, controller),
          ),
        };
      },
    );
  }

  Future<void> _start(
    BuildContext context,
    WidgetRef ref,
    PayToClaimController controller,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await controller.claim(projectId);

    if (!context.mounted) return;

    switch (outcome.state) {
      case PayState.verified:
        // The ONLY path to the success dialog, and it is reached only when the
        // backend confirmed the payment.
        await PurchaseSuccessDialog.show(
          context,
          projectId: projectId,
          projectTitle: projectTitle,
          amountLabel: amountLabel,
        );
        // Make the card re-check and settle on the download actions.
        ref.invalidate(purchaseStatusProvider(projectId));
      case PayState.cancelled:
        // Deliberately silent. Dismissing a payment sheet is a normal thing to
        // do and must not be dressed up as an error.
        break;
      default:
        messenger.showSnackBar(
          SnackBar(
            content: Text(outcome.message),
            action: outcome.canRetry
                ? SnackBarAction(
                    label: 'Retry',
                    onPressed: () => _start(context, ref, controller),
                  )
                : null,
          ),
        );
    }
  }
}

/// Shown while the backend is being asked whether the project is owned.
class _CheckingPurchase extends StatelessWidget {
  const _CheckingPurchase();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton.icon(
        // Not tappable: there is nothing to do until the answer arrives.
        onPressed: null,
        icon: const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        label: const Text('Checking purchase...'),
      ),
    );
  }
}

class _PayButton extends StatelessWidget {
  final bool busy;
  final VoidCallback? onPressed;

  const _PayButton({required this.busy, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      // 48dp minimum touch target.
      height: 48,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : const Icon(Icons.lock_open, size: 20),
        label: Text(busy ? 'Opening payment...' : 'Pay to Claim'),
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}

class _FailureNotice extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _FailureNotice({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 20, color: Colors.red.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: Colors.red.shade900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Try again'),
            ),
          ),
        ],
      ),
    );
  }
}
