import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../payments/presentation/pay_to_claim_button.dart';
import '../../models/chat_message.dart';

/// The automatic seller reply, with the "Pay to Claim" action beneath it.
///
/// Rendered as a visually distinct block rather than an ordinary bubble
/// because a student must never be able to mistake a payment prompt for
/// something the seller personally typed — that is exactly the shape of a
/// phishing message, and this one arrives inside a real conversation. The block
/// is labelled as coming from [kSystemSenderLabel] ("Admin") on purpose: the
/// label is the agreed presentation for this server-generated card, while the
/// message body and the stored sender identity are unchanged.
///
/// Three deliberate details:
///   * The sender label is part of the bubble, not a tooltip.
///   * The bubble is full width, not sized to its text, so the CTA is always
///     reachable and never a narrow tap target.
///   * Swipe-to-reply is NOT available: an automatic message is not something a
///     student can meaningfully quote back to the seller.
class SystemMessageBubble extends StatelessWidget {
  final ChatMessage message;

  /// Project name to show on the card, when it is known. Optional: the card is
  /// still valid without it (the message text and CTA do not depend on it).
  final String? projectTitle;

  /// Formatted price to show beside the project name, when it is known.
  final String? amountLabel;

  const SystemMessageBubble({
    super.key,
    required this.message,
    this.projectTitle,
    this.amountLabel,
  });

  @override
  Widget build(BuildContext context) {
    final projectId = message.projectId;
    final displayTitle =
        (projectTitle != null && projectTitle!.trim().isNotEmpty)
        ? projectTitle!.trim()
        : null;
    final displayAmount =
        (amountLabel != null && amountLabel!.trim().isNotEmpty)
        ? amountLabel!.trim()
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.primary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 16,
                  color: AppTheme.primary.withValues(alpha: 0.8),
                ),
                const SizedBox(width: 6),
                Text(
                  kSystemSenderLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppTheme.primary,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              message.text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppTheme.textPrimary,
                height: 1.4,
              ),
            ),
            // Which project this card is for, and its price. Both come from the
            // conversation's project (the message's own project ref, or the
            // chat's `lastProject`), and are display-only: the purchase itself is
            // validated server-side. Hidden when unknown rather than showing a
            // placeholder, so the card never invents a name or a price.
            if (displayTitle != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(
                    Icons.folder_zip_outlined,
                    size: 16,
                    color: AppTheme.textPrimary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  if (displayAmount != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      displayAmount,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ],
            // The CTA is rendered ONLY when the project id is known. Without it
            // there is nothing to charge for, and a button that could only
            // fail is worse than no button.
            if (projectId != null && projectId.isNotEmpty) ...[
              const SizedBox(height: 14),
              PayToClaimButton(
                projectId: projectId,
                projectTitle: displayTitle ?? 'this project',
                amountLabel: amountLabel,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
