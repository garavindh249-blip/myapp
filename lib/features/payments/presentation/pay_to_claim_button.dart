import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/auth/auth_guard.dart';
import '../../../features/auth/auth_controller.dart' show authStateProvider;
import '../providers/payment_providers.dart';
import 'project_download_action.dart';
import 'purchase_success_dialog.dart';

/// The single shared Buy / Pay-to-Claim button widget used across the app
/// (Project Detail screen, Chat payment card, etc.).
///
/// Features:
///   * Hero CTA styling: height 56, full width, rounded (AppTheme.brMd), subtle shadow.
///   * Dedicated money action accent from AppTheme (`moneyActionOf`).
///   * Label: "Buy now · ₹<price>" or "Buy now".
///   * Robust states: checking, busy, unavailable, failed (with inline error + Retry using ColorScheme error), verified (download).
///   * Two-pulse blink highlight support via [highlightToken].
class PayToClaimButton extends ConsumerStatefulWidget {
  final String projectId;
  final String projectTitle;
  final String? amountLabel;
  final bool isDisabled;
  final VoidCallback? onDownloaded;
  final int highlightToken;

  const PayToClaimButton({
    super.key,
    required this.projectId,
    required this.projectTitle,
    this.amountLabel,
    this.isDisabled = false,
    this.onDownloaded,
    this.highlightToken = 0,
  });

  @override
  ConsumerState<PayToClaimButton> createState() => _PayToClaimButtonState();
}

class _PayToClaimButtonState extends ConsumerState<PayToClaimButton>
    with SingleTickerProviderStateMixin {
  AnimationController? _blink;
  int _blinkRunCount = 0;

  /// Ensures a purchase that was queued behind login is resumed only once.
  bool _purchaseResumeScheduled = false;

  @visibleForTesting
  int get blinkRunCount => _blinkRunCount;

  static final TweenSequence<double> _sequence = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: 0, end: 1)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 1,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1, end: 0)
          .chain(CurveTween(curve: Curves.easeIn)),
      weight: 1,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 0, end: 1)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 1,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1, end: 0)
          .chain(CurveTween(curve: Curves.easeIn)),
      weight: 1,
    ),
  ]);

  @override
  void initState() {
    super.initState();
    if (widget.highlightToken > 0) {
      _startBlink();
    }
  }

  @override
  void didUpdateWidget(PayToClaimButton oldWidget) {
    super.didUpdateWidget(oldWidget);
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
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 880),
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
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

    // A guest tapped Buy, chose to log in and came back. Resume the purchase
    // exactly once, only after the auth state is actually signed in.
    final pending = ref.watch(pendingActionProvider);
    if (pending != null &&
        pending.type == ProtectedActionType.purchaseProject &&
        pending.entityId == widget.projectId) {
      _schedulePurchaseResume(controller);
    }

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
        } else if (widget.isDisabled) {
          content = const _UnavailableButton();
        } else if (statusAsync.isLoading && controller.state == PayState.idle) {
          content = const _CheckingPurchase();
        } else {
          content = switch (controller.state) {
            PayState.failed when controller.message.isNotEmpty => _FailureNotice(
                message: controller.message,
                onRetry: () => _start(context, controller),
              ),
            PayState.cancelled => _BuyActionButton(
                busy: false,
                amountLabel: widget.amountLabel,
                onPressed: () => _start(context, controller),
              ),
            _ => _BuyActionButton(
                busy: controller.isBusy,
                amountLabel: widget.amountLabel,
                onPressed: controller.isBusy
                    ? null
                    : () => _start(context, controller),
              ),
          };
        }

        return _BlinkHighlight(
          animation: _blink,
          child: content,
        );
      },
    );
  }

  /// Resumes a purchase queued before login.
  ///
  /// Waits (bounded) for [authStateProvider] to report the signed-in user, then
  /// consumes the pending action BEFORE starting checkout. If the wait expires,
  /// nothing is consumed: the pending action stays available for the next build
  /// or a retry by the user.
  void _schedulePurchaseResume(PayToClaimController controller) {
    if (_purchaseResumeScheduled) return;
    _purchaseResumeScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (var i = 0; i < 20; i++) {
        if (!mounted) return;
        if (ref.read(authStateProvider).valueOrNull != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!mounted) return;
      if (ref.read(authStateProvider).valueOrNull == null) {
        // Let a later rebuild try again rather than losing the purchase.
        _purchaseResumeScheduled = false;
        return;
      }

      final action = takePendingAction(
        ref,
        type: ProtectedActionType.purchaseProject,
        entityId: widget.projectId,
      );
      if (action == null) return;
      await _start(context, controller);
    });
  }

  Future<void> _start(
    BuildContext context,
    PayToClaimController controller,
  ) async {
    executeWithAuth(
      ref: ref,
      context: context,
      type: ProtectedActionType.purchaseProject,
      entityId: widget.projectId,
      onAuthenticated: () async {
        debugPrint('[BUY] tap received projectId=${widget.projectId}');
        final statusAsync = ref.read(purchaseStatusProvider(widget.projectId));
        if (statusAsync.valueOrNull?.verified ?? false) return;

        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        final outcome = await controller.claim(widget.projectId);
        debugPrint(
          '[BUY] claim finished state=${outcome.state} message="${outcome.message}"',
        );

        if (!mounted) return;

        switch (outcome.state) {
          case PayState.verified:
            await PurchaseSuccessDialog.show(
              context,
              projectId: widget.projectId,
              projectTitle: widget.projectTitle,
              amountLabel: widget.amountLabel,
            );
            ref.invalidate(purchaseStatusProvider(widget.projectId));
          case PayState.cancelled:
            break;
          default:
            // Persistent inline error handled via state, but also keep snackbar fallback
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
      },
    );
  }
}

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
        final t = _PayToClaimButtonState._sequence.evaluate(animation);
        if (t <= 0) return cachedChild!;

        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: AppTheme.brMd,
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

class _CheckingPurchase extends StatelessWidget {
  const _CheckingPurchase();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: OutlinedButton.icon(
        onPressed: null,
        icon: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSurfaceVariant),
        ),
        label: Text('Checking purchase...'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: const RoundedRectangleBorder(borderRadius: AppTheme.brMd),
        ),
      ),
    );
  }
}

class _UnavailableButton extends StatelessWidget {
  const _UnavailableButton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: FilledButton.icon(
        onPressed: null,
        icon: const Icon(Icons.remove_circle_outline, size: 20),
        label: const Text('Currently unavailable'),
        style: FilledButton.styleFrom(
          backgroundColor: scheme.surfaceContainerHigh,
          foregroundColor: scheme.onSurfaceVariant,
          minimumSize: const Size.fromHeight(56),
          shape: const RoundedRectangleBorder(borderRadius: AppTheme.brMd),
        ),
      ),
    );
  }
}

class _BuyActionButton extends StatelessWidget {
  final bool busy;
  final String? amountLabel;
  final VoidCallback? onPressed;

  const _BuyActionButton({
    required this.busy,
    this.amountLabel,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.moneyActionOf(context);
    final foreground = AppTheme.moneyActionOnOf(context);
    final labelText = (amountLabel != null && amountLabel!.isNotEmpty)
        ? (amountLabel!.startsWith('₹') ? 'Buy now · $amountLabel' : 'Buy now · ₹$amountLabel')
        : 'Buy now';

    return SizedBox(
      width: double.infinity,
      height: 56,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: AppTheme.brMd,
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.25),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: FilledButton.icon(
          onPressed: onPressed,
          icon: busy
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation<Color>(foreground),
                  ),
                )
              : Icon(Icons.shopping_bag_outlined, size: 20, color: foreground),
          label: Text(
            busy ? 'Opening payment...' : labelText,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: foreground),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: foreground,
            minimumSize: const Size.fromHeight(56),
            shape: const RoundedRectangleBorder(borderRadius: AppTheme.brMd),
            elevation: 0,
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
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: AppTheme.brMd,
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 20, color: scheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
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
              label: const Text('Retry'),
              style: TextButton.styleFrom(
                foregroundColor: scheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
