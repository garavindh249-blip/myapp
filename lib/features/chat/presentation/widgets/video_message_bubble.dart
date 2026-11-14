import 'package:flutter/material.dart';

import '../../data/voice_recorder.dart';
import '../../models/chat_message.dart';
import 'media_palette.dart';

/// Video bubble: thumbnail placeholder with a play icon, size and duration.
///
/// There is no real thumbnail: `video_thumbnail` is Android-only, so a second
/// thumbnail path was not worth a dependency. Duration is usually absent
/// because there is no cross-platform way to read it before upload, and
/// messages are immutable so it cannot be written back later.
class VideoMessageBubble extends StatelessWidget {
  final String chatId;
  final ChatMessage message;
  final bool isMine;

  final double? progress;
  final bool failed;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;
  final VoidCallback? onOpen;

  VideoMessageBubble({
    super.key,
    required this.chatId,
    required this.message,
    required this.isMine,
    this.progress,
    this.failed = false,
    this.onRetry,
    this.onCancel,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final palette = MediaPalette.forMine(context, isMine);

    if (failed) {
      return _VideoFailed(
        palette: palette,
        onRetry: onRetry,
        onCancel: onCancel,
      );
    }

    final media = message.media;
    final pending = progress != null;
    final fraction = (progress != null && progress! > 0) ? progress! : null;

    return GestureDetector(
      onTap: pending ? null : onOpen,
      child: Column(
        crossAxisAlignment: isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              Container(
                width: 240,
                height: 150,
                decoration: BoxDecoration(
                  color: Color(0xFF2B2A38),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: Icon(
                    pending ? Icons.movie_outlined : Icons.play_circle_fill,
                    size: pending ? 44 : 52,
                    color: Colors.white70,
                  ),
                ),
              ),
              if (pending)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 120,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              // `null` means indeterminate, which is the honest
                              // rendering when the byte count is not yet known
                              // rather than an invented percentage.
                              value: fraction,
                              minHeight: 3,
                              backgroundColor: Colors.white24,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 10),
                        Text(
                          fraction != null
                              ? 'Uploading video… ${(fraction * 100).round()}%'
                              : 'Uploading video…',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (media != null)
            Padding(
              padding: EdgeInsets.fromLTRB(2, 5, 2, 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.videocam_outlined, size: 13, color: palette.muted),
                  SizedBox(width: 4),
                  Text(
                    [
                      if (media.durationMs != null)
                        formatDuration(media.durationMs!),
                      formatBytes(media.size),
                    ].join(' · '),
                    style: TextStyle(fontSize: 11, color: palette.muted),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _VideoFailed extends StatelessWidget {
  final MediaPalette palette;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  const _VideoFailed({required this.palette, this.onRetry, this.onCancel});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minWidth: 200),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 18, color: palette.onSurface),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              'Video could not be uploaded',
              style: TextStyle(fontSize: 13, color: palette.foreground),
            ),
          ),
          if (onRetry != null)
            IconButton(
              icon: Icon(Icons.refresh, size: 18, color: palette.onSurface),
              tooltip: 'Retry',
              visualDensity: VisualDensity.compact,
              onPressed: onRetry,
            ),
          if (onCancel != null)
            IconButton(
              icon: Icon(Icons.close, size: 18, color: palette.quietAction),
              tooltip: 'Cancel',
              visualDensity: VisualDensity.compact,
              onPressed: onCancel,
            ),
        ],
      ),
    );
  }
}
