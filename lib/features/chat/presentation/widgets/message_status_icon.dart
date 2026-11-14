import 'package:flutter/material.dart';

import '../../models/chat_message.dart';

/// Delivery state of one of MY messages.
///
/// `sending` -> clock, `failed` -> warning + retry,
/// stored -> single tick, `readByOther` -> double tick.
class MessageStatusIcon extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback? onRetry;

  MessageStatusIcon({super.key, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    if (message.pending == PendingState.failed) {
      return _action(
        icon: Icons.error_outline,
        color: Color(0xFFE5484D),
        tooltip: 'Not sent. Tap to retry.',
        onTap: onRetry,
      );
    }
    if (message.pending == PendingState.sending) {
      return _action(
        icon: Icons.schedule,
        color: Colors.white70,
        tooltip: 'Sending',
        onTap: null,
      );
    }
    return _action(
      icon: message.readByOther ? Icons.done_all : Icons.done,
      color: message.readByOther ? Color(0xFFB9F6CA) : Colors.white70,
      tooltip: message.readByOther ? 'Seen' : 'Sent',
      onTap: null,
    );
  }

  Widget _action({
    required IconData icon,
    required Color color,
    required String tooltip,
    VoidCallback? onTap,
  }) {
    final glyph = Icon(icon, size: 15, color: color);
    if (onTap == null) {
      return Tooltip(message: tooltip, child: glyph);
    }
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(padding: EdgeInsets.all(2), child: glyph),
      ),
    );
  }
}
