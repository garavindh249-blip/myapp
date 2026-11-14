import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/payment_api.dart';
import '../data/project_download_service.dart';
import '../providers/payment_providers.dart';

/// How long the "Saved as ..." confirmation stays on screen.
///
/// Five seconds exactly, per the brief. It is a confirmation, not an alert: long
/// enough to read and to use its Share action, short enough not to linger.
Duration kDownloadConfirmationDuration = Duration(seconds: 5);

/// The five-second "Saved as ..." confirmation, carrying its Share action.
///
/// `persist: false` is REQUIRED here, not cosmetic. This Flutter SDK's
/// [SnackBar] keeps ANY snack bar that carries an action on screen indefinitely
/// unless `persist` is set explicitly — its default is `action != null` — which
/// would silently turn this five-second confirmation into a permanent banner
/// (verified on the Android emulator). Passing `persist: false` restores the
/// documented [SnackBar.duration] timeout while the Share action stays usable
/// for that whole window.
SnackBar buildDownloadSavedSnackBar({
  required String message,
  required VoidCallback onShare,
}) {
  return SnackBar(
    content: Text(message),
    duration: kDownloadConfirmationDuration,
    persist: false,
    action: SnackBarAction(label: 'Share', onPressed: onShare),
  );
}

/// The post-payment success dialog.
///
/// SHOWN ONLY AFTER THE BACKEND HAS VERIFIED THE PAYMENT. This is the single
/// most important rule in the whole flow: the Razorpay client callback is never
/// sufficient. [PayToClaimController.claim] returns `verified` only when
/// `razorpay-verify-payment` has confirmed the signature AND reconciled the
/// payment with Razorpay's own API, and this dialog is only reachable from that
/// state. There is deliberately no code path that opens it on a client-side
/// "success" flag.
///
/// If the student dismisses it, the purchase is NOT undone — it is recorded
/// server-side and stays reachable from My Purchases, which is the correct
/// behaviour for a dialog that is only an announcement.
class PurchaseSuccessDialog extends ConsumerStatefulWidget {
  final String projectId;
  final String projectTitle;
  final String? amountLabel;

  PurchaseSuccessDialog({
    super.key,
    required this.projectId,
    required this.projectTitle,
    this.amountLabel,
  });

  /// Shows the dialog. Returns true when the student asked to download.
  static Future<bool> show(
    BuildContext context, {
    required String projectId,
    required String projectTitle,
    String? amountLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      // `barrierDismissible: false` would trap the student; they must always
      // have a way out, including with the Android back gesture.
      builder: (_) => PurchaseSuccessDialog(
        projectId: projectId,
        projectTitle: projectTitle,
        amountLabel: amountLabel,
      ),
    );
    return result ?? false;
  }

  @override
  ConsumerState<PurchaseSuccessDialog> createState() =>
      _PurchaseSuccessDialogState();
}

class _PurchaseSuccessDialogState extends ConsumerState<PurchaseSuccessDialog> {
  bool _downloading = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      // Scrollable so the content survives a small screen or a large text
      // scale rather than overflowing.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_circle,
                  size: 44,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            SizedBox(height: 16),
            // Required wording, verbatim.
            Text(
              'Congratulations!',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'You got the project.',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            if (widget.amountLabel != null) ...[
              SizedBox(height: 8),
              Text(
                'Paid ${widget.amountLabel} (test payment)',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
            SizedBox(height: 8),
            Text(
              widget.projectTitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (_downloading) ...[
              SizedBox(height: 20),
              const _DownloadProgress(),
            ],
          ],
        ),
      ),
      actions: [
        // A dismiss action as well as the back gesture, so the dialog is never
        // a trap on a device without a back button.
        TextButton(
          onPressed: _downloading
              ? null
              : () => Navigator.of(context).pop(false),
          child: Text('Later'),
        ),
        FilledButton.icon(
          onPressed: _downloading ? null : _download,
          icon: Icon(Icons.download),
          label: Text('Download Project'),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            // 48dp minimum touch target.
            minimumSize: Size(0, 48),
          ),
        ),
      ],
    );
  }

  Future<void> _download() async {
    setState(() => _downloading = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      final result = await downloadProject(
        projectId: widget.projectId,
        projectTitle: widget.projectTitle,
        onProgress: null,
      );

      if (!mounted) return;

      // null => the student dismissed the save-location picker. Keep the dialog
      // open so they can try again, and say so plainly rather than implying an
      // error.
      if (result == null) {
        setState(() => _downloading = false);
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(content: Text('Download cancelled.')),
        );
        return;
      }

      navigator.pop(true);

      final savedMessage = result.isLocalFile
          ? 'Saved as $kProjectArchiveFileName '
                '(${formatBytes(result.sizeBytes)})'
          : 'Downloaded $kProjectArchiveFileName '
                '(${formatBytes(result.sizeBytes)})';
      messenger.clearSnackBars();
      messenger.showSnackBar(
        result.isLocalFile
            ? buildDownloadSavedSnackBar(
                message: savedMessage,
                onShare: () => _share(result.path),
              )
            : SnackBar(
                content: Text(savedMessage),
                duration: kDownloadConfirmationDuration,
              ),
      );
    } on PaymentException catch (error) {
      if (!mounted) return;
      setState(() => _downloading = false);
      messenger.clearSnackBars();
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on FileActionException catch (error) {
      if (!mounted) return;
      setState(() => _downloading = false);
      messenger.clearSnackBars();
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _share(String path) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await shareDownloadedProject(path);
    } on FileActionException catch (error) {
      messenger.clearSnackBars();
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress();

  @override
  Widget build(BuildContext context) {
    // Indeterminate on purpose. The transfer is a single streamed response
    // whose Content-Length is not always reported, so a determinate bar would
    // have to guess. An honest "working" indicator beats a percentage that
    // jumps around.
    return Column(
      children: [
        LinearProgressIndicator(),
        SizedBox(height: 8),
        Text('Downloading your project...'),
      ],
    );
  }
}
