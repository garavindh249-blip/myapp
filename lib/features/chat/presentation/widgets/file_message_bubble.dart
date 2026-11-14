import 'package:flutter/material.dart';

import '../../models/chat_message.dart';
import 'image_message_bubble.dart';
import 'media_palette.dart';

/// Extension -> icon + colour for the file-type badge.
({IconData icon, Color color}) fileTypeStyle(String fileName) {
  final ext = fileName.toLowerCase().split('.').last;
  switch (ext) {
    case 'zip':
      return (icon: Icons.folder_zip_outlined, color: Color(0xFFFFB300));
    case 'rar':
    case '7z':
      return (icon: Icons.folder_zip_outlined, color: Color(0xFF8D6E63));
    case 'pdf':
      return (
        icon: Icons.picture_as_pdf_outlined,
        color: Color(0xFFE5484D),
      );
    case 'doc':
    case 'docx':
      return (icon: Icons.description_outlined, color: Color(0xFF2B579A));
    case 'ppt':
    case 'pptx':
      return (icon: Icons.slideshow_outlined, color: Color(0xFFD24726));
    case 'xls':
    case 'xlsx':
      return (icon: Icons.table_chart_outlined, color: Color(0xFF217346));
    case 'txt':
      return (icon: Icons.subject_outlined, color: Color(0xFF5C6BC0));
    default:
      return (icon: Icons.insert_drive_file_outlined, color: Colors.white70);
  }
}

/// Document bubble: type icon, file name, size and a Download button.
///
/// This is how the owner sends a project `.zip` to a student.
class FileMessageBubble extends StatelessWidget {
  final String chatId;
  final ChatMessage message;
  final bool isMine;

  final double? progress;
  final bool failed;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  FileMessageBubble({
    super.key,
    required this.chatId,
    required this.message,
    required this.isMine,
    this.progress,
    this.failed = false,
    this.onRetry,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final media = message.media;
    final palette = MediaPalette.forMine(context, isMine);

    if (failed) {
      return _FileFailed(
        palette: palette,
        onRetry: onRetry,
        onCancel: onCancel,
      );
    }

    // An upload still in flight has no `ChatMediaRef` yet, so the name comes
    // from the retry payload the chat screen attaches to the pending row.
    final name = media?.fileName ?? message.retryPayload?.fileName ?? '';
    final style = fileTypeStyle(name);

    final pending = progress != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(style.icon, color: palette.onSurface, size: 22),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name.isEmpty ? 'File' : name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                    color: palette.foreground,
                  ),
                ),
                SizedBox(height: 3),
                if (pending)
                  Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: progress == 0 ? null : progress,
                        minHeight: 3,
                        backgroundColor: palette.progressTrack,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          palette.progressValue,
                        ),
                      ),
                    ),
                  ),
                // The size stays on screen while downloading: it is metadata the
                // user needs to judge the file, and hiding it until the very
                // end is what made the card look unfinished.
                Text(
                  [
                    if (media != null) formatBytes(media.size),
                    if (pending) 'Uploading…',
                  ].join(media != null && pending ? ' · ' : ''),
                  style: TextStyle(fontSize: 11, color: palette.muted),
                ),
              ],
            ),
          ),
          SizedBox(width: 8),
          // Always present so the row does not reflow when the upload lands.
          MediaDownloadButton(chatId: chatId, media: media, fallbackName: name),
        ],
      ),
    );
  }
}

class _FileFailed extends StatelessWidget {
  final MediaPalette palette;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  const _FileFailed({required this.palette, this.onRetry, this.onCancel});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 18, color: palette.onSurface),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              'File could not be uploaded',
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

/// One row in the shared-media "Files" section.
class FileMediaRow extends StatelessWidget {
  final String chatId;
  final ChatMediaRef media;
  final String subtitle;

  FileMediaRow({
    super.key,
    required this.chatId,
    required this.media,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final style = fileTypeStyle(media.fileName);
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: style.color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(style.icon, color: style.color, size: 20),
      ),
      title: Text(media.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('$subtitle · ${formatBytes(media.size)}'),
      trailing: MediaDownloadButton(chatId: chatId, media: media),
    );
  }
}
