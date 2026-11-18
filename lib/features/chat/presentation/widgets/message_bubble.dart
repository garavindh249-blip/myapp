import 'package:flutter/material.dart';

import '../../models/chat_message.dart';
import '../../models/chat_summary.dart';
import '../../utils/chat_time.dart';
import 'chat_avatar.dart';
import 'file_message_bubble.dart';
import 'image_message_bubble.dart';
import 'message_status_icon.dart';
import 'project_card_bubble.dart';
import 'request_card_bubble.dart';
import 'swipe_to_reply.dart';
import 'video_message_bubble.dart';
import 'system_message_bubble.dart';
import 'voice_message_bubble.dart';

/// One message row.
///
/// [isMine] is decided by the VIEWER, not by the stored role: a student sees
/// their own messages on the right (indigo), the owner sees their replies on
/// the right and everything from the student on the left (white).
class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMine;

  /// Avatar of the other side, shown next to incoming bubbles only.
  final String? otherAvatarUrl;
  final String otherName;
  final VoidCallback? onRetry;

  /// Required by every media body, which fetches bytes through the
  /// `telegram-file` function and must prove it may read this chat.
  final String? chatId;

  /// Opens the full-screen viewer for an image or video bubble.
  final VoidCallback? onOpenMedia;

  /// Cancels a failed media upload.
  final VoidCallback? onCancel;

  /// Swipe right on this message to reply to it.
  final VoidCallback? onReply;

  /// Role of the VIEWER ('student' / 'owner'), used to resolve who a quoted
  /// message came from.
  final String mySenderRole;

  /// Title shown on the automatic reply, so the "Pay to Claim" button can name
  /// the project being bought. Optional: it is display-only and the button
  /// still works without it.
  final String? projectTitle;

  /// Formatted price, shown under the automatic reply. Display-only.
  final String? amountLabel;

  /// Passed through to the system bubble's Pay to Claim button: a strictly
  /// increasing value blinks it exactly twice. Zero (the default) means no
  /// highlight, so every other call site is unaffected.
  final int highlightToken;

  MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.otherName,
    this.otherAvatarUrl,
    this.onRetry,
    this.chatId,
    this.onOpenMedia,
    this.onCancel,
    this.onReply,
    this.mySenderRole = 'student',
    this.projectTitle,
    this.amountLabel,
    this.highlightToken = 0,
  });

  @override
  Widget build(BuildContext context) {
    // The automatic seller reply gets its own block, with the "Pay to Claim"
    // CTA and an explicit "Admin" label. It is dispatched BEFORE any of the
    // ordinary bubble layout so it can never be mistaken for something the
    // seller personally typed, and so it is never wrapped in the swipe-to-reply
    // gesture that ordinary messages support.
    if (message.isSystemMessage) {
      return SystemMessageBubble(
        message: message,
        projectTitle: projectTitle,
        amountLabel: amountLabel,
        highlightToken: highlightToken,
      );
    }

    final card = message.project != null
        ? ProjectCardBubble(
            project: message.project!,
            onLightBackground: !isMine,
          )
        : message.request != null
        ? RequestCardBubble(
            request: message.request!,
            onLightBackground: !isMine,
          )
        : null;

    final hasText = message.text.trim().isNotEmpty;
    final media = _mediaBody();
    final quote = _replyQuote(context);

    return SwipeToReply(
      onReply: onReply,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: Row(
          mainAxisAlignment: isMine
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!isMine) ...[
              ChatAvatar(name: otherName, photoUrl: otherAvatarUrl, radius: 14),
              SizedBox(width: 8),
            ],
            Flexible(
              child: Column(
                crossAxisAlignment: isMine
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  if (hasText)
                    _Bubble(
                      isMine: isMine,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (quote != null) ...[quote, SizedBox(height: 6)],
                          Text(
                            message.text,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.35,
                              color: isMine
                                  ? Colors.white
                                  : Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (media != null) ...[
                    if (hasText) SizedBox(height: 6),
                    _Bubble(
                      isMine: isMine,
                      padding: EdgeInsets.zero,
                      child: media,
                    ),
                  ],
                  if (card != null) ...[
                    if (hasText || media != null) SizedBox(height: 6),
                    _Bubble(
                      isMine: isMine,
                      padding: EdgeInsets.zero,
                      child: card,
                    ),
                  ],
                  SizedBox(height: 2),
                  _Meta(isMine: isMine, message: message, onRetry: onRetry),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The quoted original shown at the top of a reply bubble, or null when this
  /// message is not a reply.
  ///
  /// Built purely from the [ChatReplyRef] SNAPSHOT, so it renders identically
  /// after an app restart and still renders when the original message has been
  /// deleted — no second read and no dangling reference.
  ///
  /// The sender LABEL is resolved from the viewer's own role, never from
  /// `replyTo.senderRole`: that string is written by the client, so trusting it
  /// would let anyone label their message as the owner's. Because the answer is
  /// always either "You" or the viewer's known counterpart, a forged role can
  /// at worst make a reply look like it answers the viewer's own message.
  Widget? _replyQuote(BuildContext context) {
    final reply = message.replyTo;
    if (reply == null) return null;

    final isFromMe = reply.senderRole == mySenderRole;
    final label = isFromMe ? 'You' : otherName;

    // The stored preview is the original text, so it is rendered with plain
    // Text. It is never interpolated into markup.
    final preview = reply.preview.trim();
    final scheme = Theme.of(context).colorScheme;

    return Container(
      constraints: BoxConstraints(maxWidth: 220),
      padding: EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: isMine ? Colors.white70 : scheme.primary,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: isMine ? Colors.white : scheme.primary,
            ),
          ),
          // An empty preview means the original had no renderable content; the
          // name alone still reads correctly.
          if (preview.isNotEmpty)
            Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: isMine ? Colors.white70 : scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  /// The attachment body for the four media types, or null for text/project/
  /// request messages.
  ///
  /// A failed upload shows its Retry/Cancel tile instead of the media, and a
  /// still-uploading one shows the progress bar over a dimmed preview.
  Widget? _mediaBody() {
    if (!message.type.isMedia) return null;

    final media = message.media;

    // A message that is still on its way to Telegram has NO `media` yet — a
    // `ChatMediaRef` only exists once the upload has been accepted. The old
    // `media == null` guard therefore returned null for EVERY optimistic
    // message, which is why sending a video appeared to do nothing at all: the
    // progress overlay, the local photo preview and the Retry/Cancel tiles were
    // all unreachable dead code behind this one condition. Pending media now
    // renders a placeholder and fills in when the server snapshot arrives.
    final isOptimistic = message.isPending || media == null;
    if (media == null && !isOptimistic) return null;

    final chatId = this.chatId;
    if (chatId == null || chatId.isEmpty) return null;

    final failed = message.pending == PendingState.failed;
    final progress = failed ? null : message.uploadProgress;

    switch (message.type) {
      case ChatMessageType.image:
        return ImageMessageBubble(
          chatId: chatId,
          message: message,
          isMine: isMine,
          progress: progress,
          failed: failed,
          localPreview: message.localPreview,
          onOpen: onOpenMedia,
          onRetry: failed ? onRetry : null,
          onCancel: failed ? onCancel : null,
        );
      case ChatMessageType.voice:
        return VoiceMessageBubble(
          chatId: chatId,
          message: message,
          isMine: isMine,
          progress: progress,
          failed: failed,
          onRetry: failed ? onRetry : null,
          onCancel: failed ? onCancel : null,
          error: message.retryPayload == null ? null : 'Upload failed',
        );
      case ChatMessageType.video:
        return VideoMessageBubble(
          chatId: chatId,
          message: message,
          isMine: isMine,
          progress: progress,
          failed: failed,
          onRetry: failed ? onRetry : null,
          onCancel: failed ? onCancel : null,
          onOpen: onOpenMedia,
        );
      case ChatMessageType.file:
        return FileMessageBubble(
          chatId: chatId,
          message: message,
          isMine: isMine,
          progress: progress,
          failed: failed,
          onRetry: failed ? onRetry : null,
          onCancel: failed ? onCancel : null,
        );
      case ChatMessageType.text:
      case ChatMessageType.project:
      case ChatMessageType.request:
        return null;
      case ChatMessageType.system:
        // Unreachable in practice: `build` dispatches system messages to
        // [SystemMessageBubble] before reaching this function. Returning null
        // keeps the switch exhaustive so adding a type can never silently
        // produce a missing branch.
        return null;
    }
  }
}

/// The coloured rounded shape around the content.
class _Bubble extends StatelessWidget {
  final Widget child;
  final bool isMine;
  final EdgeInsets? padding;

  const _Bubble({required this.child, required this.isMine, this.padding});

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(18);
    // One corner is squared so the bubble "points" at its sender.
    final shape = BorderRadius.only(
      topLeft: radius,
      topRight: radius,
      bottomLeft: isMine ? radius : Radius.circular(4),
      bottomRight: isMine ? Radius.circular(4) : radius,
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sentColor = isDark
        ? const Color(0xFF4338CA)
        : Theme.of(context).colorScheme.primary;
    final receivedColor = Theme.of(context).colorScheme.surfaceContainerHigh;

    return Container(
      padding: padding ?? EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isMine ? sentColor : receivedColor,
        borderRadius: shape,
        border: isMine
            ? null
            : Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.05),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Time below my bubble, ticks after it. On the other side only the time.
class _Meta extends StatelessWidget {
  final bool isMine;
  final ChatMessage message;
  final VoidCallback? onRetry;

  const _Meta({required this.isMine, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          ChatTime.clock(message.createdAt.toLocal()),
          style: TextStyle(
            fontSize: 12,
            // The timestamp sits below the bubble on the chat background, so
            // it uses the theme's muted text in both modes.
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        if (isMine) ...[
          SizedBox(width: 4),
          MessageStatusIcon(message: message, onRetry: onRetry),
        ],
      ],
    );
  }
}
