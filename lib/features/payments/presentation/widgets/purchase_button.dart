import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pay_to_claim_button.dart';

/// Backward-compatible wrapper around [PayToClaimButton].
///
/// Merged into [PayToClaimButton] to ensure a single shared implementation
/// for all purchase actions across the app.
class PurchaseButton extends ConsumerWidget {
  final String projectId;
  final String projectTitle;
  final String? amountLabel;
  final bool isDisabled;
  final VoidCallback? onDownloaded;
  final int highlightToken;

  const PurchaseButton({
    super.key,
    required this.projectId,
    required this.projectTitle,
    this.amountLabel,
    this.isDisabled = false,
    this.onDownloaded,
    this.highlightToken = 0,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PayToClaimButton(
      projectId: projectId,
      projectTitle: projectTitle,
      amountLabel: amountLabel,
      isDisabled: isDisabled,
      onDownloaded: onDownloaded,
      highlightToken: highlightToken,
    );
  }
}
