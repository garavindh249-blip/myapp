import 'package:flutter/material.dart';

import '../../data/voice_recorder.dart';
import '../../models/chat_message.dart';
import '../../models/chat_summary.dart';

/// Hard limit of the composer, shared with the callers that build a draft so a
/// pre-filled line can never exceed what the field can show.
const int kChatInputMaxChars = 1000;

/// Rounded input bar: paperclip + multiline field + circular action button.
///
/// The action button is the send button while there is text, and a mic button
/// while the field is empty. While recording, the text field is replaced by a
/// live timer with a cancel (✕) and a send (●) action.
class ChatInputBar extends StatefulWidget {
  final ValueChanged<String> onSend;

  /// Text pre-filled into the composer ONCE, when the bar is first created.
  ///
  /// This is a local draft, never a message. Seeding a TextEditingController
  /// cannot send anything: `onSend` is reachable only from the Send button's
  /// onPressed below. It is applied in `initState` and never re-applied, so a
  /// rebuild can never clobber what the user has typed.
  final String? initialText;

  /// Message the next text message replies to, or null when not replying.
  final ChatMessage? replyTo;

  /// Display label for [replyTo]'s sender, resolved by the caller from the
  /// viewer's own uid — never from the client-written senderRole.
  final String? replySenderLabel;

  /// Clears the reply selection. The composer keeps its text.
  final VoidCallback? onCancelReply;

  final VoidCallback? onAttach;

  /// Tap the mic to start recording. Supplied only while idle.
  final VoidCallback? onRecordStart;

  final bool isRecording;

  /// Milliseconds elapsed in the active recording.
  final int recordingMs;

  final VoidCallback? onRecordingCancel;

  final VoidCallback? onRecordingSend;

  /// True when the microphone is blocked, so a hint strip is shown.
  final bool microphoneBlocked;

  /// False while an upload is running: the field and buttons are inert.
  final bool inputEnabled;

  /// Whether the composer clears its text after [onSend] returns.
  ///
  /// Guests set this to false: their send opens a login prompt instead of
  /// posting, and choosing "Maybe later" (or backing out of login) must leave
  /// the typed message exactly where it was.
  final bool clearAfterSend;

  ChatInputBar({
    super.key,
    required this.onSend,
    this.initialText,
    this.replyTo,
    this.replySenderLabel,
    this.onCancelReply,
    this.onAttach,
    this.onRecordStart,
    this.isRecording = false,
    this.recordingMs = 0,
    this.onRecordingCancel,
    this.onRecordingSend,
    this.microphoneBlocked = false,
    this.inputEnabled = true,
    this.clearAfterSend = true,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _hasText = false;

  static const int maxChars = kChatInputMaxChars;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);

    // Seed the draft ONCE, before the first build.
    //
    // Writing to the controller only notifies `_onChanged`, which flips a
    // bool. There is no post-frame callback, no route lifecycle hook and no
    // keyboard-submit handler wired to `onSend`, so this cannot send. The focus
    // node is deliberately NOT requested: auto-focusing pops the on-screen
    // keyboard over the chat, which the app has never done.
    final draft = widget.initialText?.trim() ?? '';
    if (draft.isNotEmpty) {
      // Clamped to the field's own limit, so the composer can never hold more
      // than it is allowed to display.
      _controller.text = draft.length <= maxChars
          ? draft
          : draft.substring(0, maxChars);
    }

    // Assigned directly rather than via setState: initState must not call it,
    // and this is what makes the Send button appear correctly on first build.
    _hasText = _controller.text.trim().isNotEmpty;
  }

  void _onChanged() {
    final has = _controller.text.trim().isNotEmpty;
    if (has != _hasText) setState(() => _hasText = has);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    // Dispatch first: the parent clears its reply selection and appends the
    // optimistic message. Clearing the controller AFTER the callback keeps
    // `_onChanged` responsible for the `_hasText` rebuild, so there is no
    // direct field assignment racing the listener.
    widget.onSend(text);
    if (widget.clearAfterSend) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.inputEnabled;

    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.microphoneBlocked) const _MicBlockedStrip(),
            if (widget.replyTo != null && !widget.isRecording)
              _ReplyPreviewStrip(
                message: widget.replyTo!,
                senderLabel: widget.replySenderLabel ?? '',
                onCancel: widget.onCancelReply,
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    icon: Icon(Icons.attach_file),
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    tooltip: 'Attach',
                    onPressed: enabled && !widget.isRecording
                        ? widget.onAttach
                        : null,
                  ),
                  Expanded(child: _buildField(enabled)),
                  SizedBox(width: 8),
                  _buildAction(enabled),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildField(bool enabled) {
    if (widget.isRecording) {
      return _RecordingField(elapsedMs: widget.recordingMs);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 900),
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        minLines: 1,
        maxLines: 5,
        maxLength: maxChars,
        enabled: enabled,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.newline,
        keyboardType: TextInputType.multiline,
        decoration: InputDecoration(
          hintText: 'Type your message...',
          counterText: '',
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.primary,
              width: 1.5,
            ),
          ),
        ),
      ),
    );
  }

  /// Send button while there is text, microphone button while there is none.
  Widget _buildAction(bool enabled) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final buttonColor = isDark
        ? const Color(0xFF4338CA)
        : Theme.of(context).colorScheme.primary;

    if (widget.isRecording) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CircleButton(
            icon: Icons.close,
            tooltip: 'Cancel recording',
            color: Color(0xFFE5484D),
            onPressed: widget.onRecordingCancel,
          ),
          SizedBox(width: 8),
          _CircleButton(
            icon: Icons.mic,
            tooltip: 'Send voice message',
            color: buttonColor,
            onPressed: widget.onRecordingSend,
          ),
        ],
      );
    }

    if (_hasText) {
      return _CircleButton(
        icon: Icons.arrow_upward,
        tooltip: 'Send',
        color: buttonColor,
        onPressed: enabled ? _send : null,
      );
    }

    return _CircleButton(
      icon: Icons.mic,
      tooltip: 'Record a voice message',
      color: buttonColor,
      onPressed: enabled ? widget.onRecordStart : null,
    );
  }
}

/// The quoted message the next send will reply to, shown above the composer.
///
/// Purely local UI state: cancelling clears the selection and leaves the typed
/// text untouched, exactly like clearing a browser search box.
class _ReplyPreviewStrip extends StatelessWidget {
  final ChatMessage message;
  final String senderLabel;
  final VoidCallback? onCancel;

  const _ReplyPreviewStrip({
    required this.message,
    required this.senderLabel,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    // Falls back to the message's own preview so a media / card target still
    // shows "Photo" or "Project: X" rather than an empty strip. Clamped here as
    // well as at write time: this reads a LIVE in-memory message, which has not
    // been through ChatReplyRef.create.
    final raw = message.replyPreviewText;
    final preview = raw.length <= kChatReplyPreviewMaxChars
        ? raw
        : raw.substring(0, kChatReplyPreviewMaxChars);
    final label = senderLabel.isEmpty ? 'Message' : senderLabel;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, 10, 4, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The accent bar used for every quote in this chat.
          Container(
            width: 3,
            height: preview.isEmpty ? 18 : 34,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                if (preview.isNotEmpty)
                  Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, size: 18),
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            tooltip: 'Cancel reply',
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;

  /// Used when [onPressed] is null. Matches the send button's disabled look.
  Color _disabledColor(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerHigh;

  final VoidCallback? onPressed;

  const _CircleButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final isDisabled = onPressed == null;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 48,
        height: 48,
        child: IconButton.filled(
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: isDisabled ? _disabledColor(context) : color,
            foregroundColor: isDisabled
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : Colors.white,
            shape: CircleBorder(),
          ),
          icon: Icon(icon, size: 22),
        ),
      ),
    );
  }
}

/// Replaces the text field while a recording is running.
class _RecordingField extends StatelessWidget {
  final int elapsedMs;

  const _RecordingField({required this.elapsedMs});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          const _PulsingDot(),
          SizedBox(width: 10),
          Text(
            formatDuration(elapsedMs),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Recording...',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1).animate(_controller),
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: Color(0xFFE5484D),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Shown under the input bar when the browser refused the microphone.
class _MicBlockedStrip extends StatelessWidget {
  const _MicBlockedStrip();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Color(0xFFFFF3E0),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.mic_off_outlined, size: 16, color: Color(0xFFB26A00)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Microphone is blocked. Allow microphone access in your browser '
              'settings, then tap the mic again.',
              style: TextStyle(fontSize: 12, color: Color(0xFF7A4B00)),
            ),
          ),
        ],
      ),
    );
  }
}
