import 'package:flutter/material.dart';

import '../../models/chat_message.dart';
import '../widgets/chat_media_image.dart';

/// Full-screen image viewer with pinch zoom.
///
/// Loads the full-size `fileId` (not the bubble thumbnail) through the
/// `telegram-file` function, cached in the shared byte cache so re-opening the
/// same photo costs no additional invocation.
class ImageViewerScreen extends StatelessWidget {
  final String chatId;
  final ChatMediaRef media;

  /// Optional caption shown under the image.
  final String? caption;

  ImageViewerScreen({
    super.key,
    required this.chatId,
    required this.media,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          caption?.isNotEmpty == true ? caption! : media.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15),
        ),
      ),
      body: Center(
        child: InteractiveViewer(
          // minScale 1 keeps the "fit to screen" view as the resting state, so
          // a stray double tap cannot leave the image un-pannable.
          minScale: 1,
          maxScale: 4,
          child: SizedBox.expand(
            child: ChatMediaImage(
              chatId: chatId,
              media: media,
              isThumbnail: false,
            ),
          ),
        ),
      ),
    );
  }
}

/// Metadata line under the media on the shared page.
String mediaSubtitle(ChatMessage message) {
  final media = message.media;
  if (media == null) return '';
  return media.size > 0 ? formatBytes(media.size) : media.fileName;
}
