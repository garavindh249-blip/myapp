import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
/// BLINK. When [highlightToken] increases (a repeat Buy scrolled the chat to
/// this card), the action area pulses its border and glow EXACTLY TWICE and
/// then returns to its normal appearance. The trigger is a monotonically
/// increasing token, never a boolean, so an unrelated rebuild or a Firestore
/// stream update with the same token can never restart the animation — only a
/// fresh, intentional Buy action can.
///
/// The download half lives in [ProjectDownloadAction], shared verbatim with the
/// My Purchases screen so both offer the same authorised action.
class PayToClaimButton extends ConsumerStatefulWidget {
  final String projectId;
  final String projectTitle;
  final String? amountLabel;
  final VoidCallback? onDownloaded;

  /// Bumped once per intentional Buy action that lands on this card.
  ///
  /// Zero means "do not highlight". A strictly LARGER value than the previous
  /// one starts exactly two blink cycles; the same value across rebuilds is
  /// ignored, which is what keeps stream updates from re-triggering the effect.
  final int highlightToken;

  const PayToClaimButton({
    super.key,
    required this.projectId,
    required this.projectTitle,
    this.amountLabel,
    this.onDownloaded,
    this.highlightToken = 0,
  });

  @override
  ConsumerState<PayToClaimButton> createState() => _PayToClaimButtonState();
}

class _PayToClaimButtonState extends ConsumerState<PayToClaimButton>
    with SingleTickerProviderStateMixin {
  /// Drives the two-blink highlight. Recreated when the token changes.
  ///
  /// A fresh controller per trigger (rather than one long-lived repeating one)
  /// is what makes "exactly two cycles" structurally true: the animation runs
  /// a FIXED sequence of two pulses and then stops on its own. There is no
  /// repeat flag that could keep it going.
  AnimationController? _blink;

  /// How many complete blink sequences this State has run. Used by tests to
  /// assert the animation runs once per token change and never on rebuilds.
  @visibleForTesting
  int get blinkRunCount => _blinkRunCount;
  int _blinkRunCount = 0;

  /// The pulse sequence: up-down, up-down, settle at 0 (normal appearance).
  ///
  /// Each half-cycle is 220 ms, so the full two-blink run is ~880 ms — long
  /// enough to read as two deliberate attention pulses, short enough not to
  /// feel like a nag. Value 0 at the end guarantees the button is left in its
  /// normal state with no lingering tint.
  static final TweenSequence<double> _sequence = TweenSequence<double>([
    // Blink 1 up.
    TweenSequenceItem(
      tween: Tween<double>(begin: 0, end: 1)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 1,
    ),
    // Blink 1 down.
    TweenSequenceItem(
      tween: Tween<double>(begin: 1, end: 0)
          .chain(CurveTween(curve: Curves.easeIn)),
      weight: 1,
    ),
    // Blink 2 up.
    TweenSequenceItem(
      tween: Tween<double>(begin: 0, end: 1)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 1,
    ),
    // Blink 2 down, and STOP at the normal appearance.
    TweenSequenceItem(
      tween: Tween<double>(begin: 1, end: 0)
          .chain(CurveTween(curve: Curves.easeIn)),
      weight: 1,
    ),
  ]);

  @override
  void initState() {
    super.initState();
    // A widget mounted with a token already > 0 (the common case: the chat
    // screen bumps the token right before this card is built) must blink too.
    // didUpdateWidget never fires on initial mount, so this is the only place
    // that can catch it.
    if (widget.highlightToken > 0) {
      _startBlink();
    }
  }

  @override
  void didUpdateWidget(PayToClaimButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // ONLY an increase starts a run. Equal or lower tokens are ignored, so
    // rebuilds and stream updates can never restart the blink.
    if (widget.highlightToken > oldWidget.highlightToken) {
      _startBlink();
    }
  }

  @override
  void dispose() {
    _blink?.dispose();
    super.dispose();
  }

  void _startBlink() {
    _blink?.dispose();
    _blinkRunCount += 1;
    // The controller length is one full two-pulse sequence; forward() runs it
    // once and stops, so the animation cannot repeat on its own.
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 880),
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        // Leave the button in its normal appearance and free the controller.
        controller.dispose();
        if (identical(_blink, controller)) _blink = null;
        setState(() {});
      }
    });
    _blink = controller;
    controller.forward();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(payToClaimControllerProvider(widget.projectId));
    final statusAsync = ref.watch(purchaseStatusProvider(widget.projectId));
    final ownedOnServer = statusAsync.valueOrNull?.verified ?? false;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final Widget content;
        if (ownedOnServer || controller.state == PayState.verified) {
          content = ProjectDownloadAction(
            projectId: widget.projectId,
            projectTitle: widget.projectTitle,
            onDownloaded: widget.onDownloaded,
          );
        } else if (statusAsync.isLoading && controller.state == PayState.idle) {
          // Still asking the backend whether this is already owned. Show a
          // neutral "checking" state rather than "Pay to Claim".
          content = const _CheckingPurchase();
        } else {
          content = switch (controller.state) {
            PayState.failed when controller.message.isNotEmpty => _FailureNotice(
                message: controller.message,
                onRetry: () => _start(context, controller),
              ),
            PayState.cancelled => _PayButton(
                busy: false,
                onPressed: () => _start(context, controller),
              ),
            _ => _PayButton(
                busy: controller.isBusy,
                onPressed: controller.isBusy
                    ? null
                    : () => _start(context, controller),
              ),
          };
        }

        // Wrap whatever action is showing (Pay, Checking, Failure, Download)
        // in the blink highlight so the student's eye is drawn to the right
        // place. With no active blink the wrapper is a plain pass-through, so
        // the normal appearance is byte-for-byte what it was before.
        return _BlinkHighlight(
          animation: _blink,
          child: content,
        );
      },
    );
  }

  Future<void> _start(
    BuildContext context,
    PayToClaimController controller,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await controller.claim(widget.projectId);

    if (!context.mounted) return;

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
        messenger.showSnackBar(
          SnackBar(
            content: Text(outcome.message),
            action: outcome.canRetry
                ? SnackBarAction(
                    label: 'Retry',
                    onPressed: () => _start(context, controller),
                  )
                : null,
          ),
        );
    }
  }
}

/// Draws a subtle attention pulse around its child while [animation] runs.
///
/// The highlight is a border + soft outer glow in the app's primary colour,
/// interpolated by the animation value. When the animation is null (no blink
/// requested) or has completed, the child is returned untouched, so the normal
/// appearance is never permanently altered.
class _BlinkHighlight extends StatelessWidget {
  final Animation<double>? animation;
  final Widget child;

  const _BlinkHighlight({required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    final animation = this.animation;
    if (animation == null) return child;

    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, cachedChild) {
        // Map the linear 0→1 controller through the two-pulse sequence so the
        // highlight rises and falls exactly twice before settling at 0.
        final t = _PayToClaimButtonState._sequence.evaluate(animation);
        if (t <= 0) return cachedChild!;

        // Subtle: a 2px primary border at full pulse, plus a soft glow that
        // never becomes a hard outline. Works on the white chat background and
        // reads clearly without being distracting.
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.85 * t),
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.35 * t),
                blurRadius: 10 * t,
                spreadRadius: 1.5 * t,
              ),
            ],
          ),
          child: cachedChild,
        );
      },
    );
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
        icon: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        label: Text('Checking purchase...'),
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
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Icon(Icons.lock_open, size: 20),
        label: Text(busy ? 'Opening payment...' : 'Pay to Claim'),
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

class _FailureNotice extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _FailureNotice({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(12),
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
              SizedBox(width: 8),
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
          SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh, size: 18),
              label: Text('Try again'),
            ),
          ),
        ],
      ),
    );
  }
}
