import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/media_api.dart';
import '../../data/media_downloader.dart';
import '../../models/chat_message.dart';
import 'chat_media_image.dart';
import 'media_palette.dart';

/// Photo bubble: square thumbnail, caption below when there is one.
///
/// Tapping opens the full-screen pinch-zoom viewer. While an upload is running
/// the local preview bytes are shown with a progress bar, and a failed upload
/// shows Retry / Cancel instead.
class ImageMessageBubble extends StatelessWidget {
  final String chatId;
  final ChatMessage message;
  final bool isMine;
  final bool onLightBackground;

  /// Upload progress 0..1, or null when the message is already stored.
  final double? progress;

  final bool failed;

  /// Local bytes of a photo that has not finished uploading.
  final List<int>? localPreview;

  final VoidCallback? onOpen;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  ImageMessageBubble({
    super.key,
    required this.chatId,
    required this.message,
    required this.isMine,
    this.onLightBackground = false,
    this.progress,
    this.failed = false,
    this.localPreview,
    this.onOpen,
    this.onRetry,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final media = message.media;

    if (failed) {
      return _FailedTile(
        label: 'Photo could not be uploaded',
        palette: MediaPalette.forMine(context, isMine),
        onRetry: onRetry,
        onCancel: onCancel,
      );
    }

    final pending = progress != null;
    final palette = MediaPalette.forMine(context, isMine);

    return Column(
      crossAxisAlignment: isMine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            GestureDetector(
              onTap: pending ? null : onOpen,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 220,
                  height: 220,
                  child: localPreview != null
                      ? Image.memory(
                          localPreview is Uint8List
                              ? localPreview as Uint8List
                              : Uint8List.fromList(localPreview!),
                          fit: BoxFit.cover,
                        )
                      : media != null
                      ? ChatMediaImage(chatId: chatId, media: media)
                      : ColoredBox(
                          color: Color(0xFF2B2A38),
                          child: Center(
                            child: Icon(
                              Icons.image_outlined,
                              size: 40,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            if (pending)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(
                    child: SizedBox(
                      width: 120,
                      child: LinearProgressIndicator(
                        value: progress == 0 ? null : progress,
                        backgroundColor: palette.progressTrack,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (!pending && media != null)
          Padding(
            padding: EdgeInsets.fromLTRB(2, 4, 2, 0),
            child: Text(
              formatBytes(media.size),
              style: TextStyle(
                fontSize: 11,
                color: MediaPalette.forMine(context, isMine).muted,
              ),
            ),
          ),
      ],
    );
  }
}

/// Shared failure tile for every media type.
class _FailedTile extends StatelessWidget {
  final String label;
  final MediaPalette palette;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  const _FailedTile({
    required this.label,
    required this.palette,
    this.onRetry,
    this.onCancel,
  });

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
              label,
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

/// Download / Open / Share control shared by every attachment type.
///
/// Three states, one widget, so a photo, a document and a voice note all behave
/// identically:
///
///  * **not downloaded** — a Download action
///  * **downloading** — a determinate bar when the transfer reports bytes, an
///    indeterminate one when it cannot, with the size still on screen
///  * **downloaded** — Open (system viewer) and Share
///
/// A file already present in the app-private `chat_media` folder is reused
/// instead of being fetched again, and it is never silently overwritten: the
/// name is disambiguated when a different file already occupies it.
class MediaDownloadButton extends StatefulWidget {
  final String chatId;
  final ChatMediaRef? media;

  /// Name to save under while the upload is still in flight, so the pending
  /// bubble can offer the same affordance once it finishes.
  final String? fallbackName;

  final bool compact;

  MediaDownloadButton({
    super.key,
    required this.chatId,
    required this.media,
    this.fallbackName,
    this.compact = false,
  });

  @override
  State<MediaDownloadButton> createState() => _MediaDownloadButtonState();
}

class _MediaDownloadButtonState extends State<MediaDownloadButton> {
  bool _busy = false;
  double? _progress;
  String? _error;

  /// Where the last successful download landed, so Open/Share can reuse it.
  String? _savedPath;

  @override
  void didUpdateWidget(MediaDownloadButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The optimistic bubble turns into the real message once the upload lands;
    // the previous state belonged to a different file and must not leak into it.
    if (oldWidget.media?.fileId != widget.media?.fileId) {
      setState(() {
        _busy = false;
        _progress = null;
        _error = null;
        _savedPath = null;
      });
    }
  }

  Future<void> _download() async {
    final media = widget.media;
    if (media == null) return;

    setState(() {
      _busy = true;
      _progress = 0;
      _error = null;
    });

    try {
      final result = await downloadChatMedia(
        chatId: widget.chatId,
        media: media,
        onProgress: (fraction) {
          if (mounted) setState(() => _progress = fraction);
        },
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
        _savedPath = result.path;
        // "Saved, but nothing on this device can open a .zip" is a SUCCESS, not
        // a failure, so it is reported as a notice and never as an error.
        _error = result.opened ? null : result.notice;
      });
    } on MediaException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _error = 'That file could not be downloaded.';
        });
      }
    }
  }

  Future<void> _open() async {
    final path = _savedPath;
    if (path == null) return;
    try {
      await openSavedFile(path);
    } on MediaException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _share() async {
    final path = _savedPath;
    if (path == null) return;
    try {
      await shareSavedFile(path);
    } on MediaException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MediaPalette.light(context);
    final name = widget.media?.fileName ?? widget.fallbackName ?? '';
    final downloaded = _savedPath != null;

    if (_busy) {
      return SizedBox(
        width: 26,
        height: 26,
        child: Tooltip(
          message: 'Downloading…',
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            value: (_progress != null && _progress! > 0) ? _progress : null,
          ),
        ),
      );
    }

    final actions = downloaded
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CircleAction(
                icon: Icons.open_in_new,
                tooltip: 'Open',
                palette: palette,
                onPressed: _open,
              ),
              SizedBox(width: 6),
              _CircleAction(
                icon: Icons.share_outlined,
                tooltip: 'Share',
                palette: palette,
                onPressed: _share,
              ),
            ],
          )
        : _CircleAction(
            icon: Icons.download,
            tooltip: 'Download${name.isEmpty ? '' : ' $name'}',
            palette: palette,
            onPressed: widget.media == null ? null : _download,
          );

    if (_error == null) return actions;

    // The message sits under the actions so the filename and size on the left
    // keep their full width and never get pushed off-screen by a long sentence.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        actions,
        SizedBox(height: 4),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 150),
          child: Text(
            _error!,
            textAlign: TextAlign.right,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.25,
              color: Color(0xFF8A6D1F),
            ),
          ),
        ),
      ],
    );
  }
}

class _CircleAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final MediaPalette palette;
  final VoidCallback? onPressed;

  const _CircleAction({
    required this.icon,
    required this.tooltip,
    required this.palette,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 32,
        height: 32,
        child: IconButton(
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            backgroundColor: palette.surface,
            foregroundColor: palette.onSurface,
            disabledForegroundColor: palette.disabled,
            shape: CircleBorder(),
          ),
          icon: Icon(icon, size: 17),
        ),
      ),
    );
  }
}
