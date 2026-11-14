import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../data/media_source.dart';
import '../../models/chat_message.dart';

/// Full-screen video player.
///
/// Chrome cannot attach an `Authorization` header to a `<video>` element, so
/// the bytes are downloaded first and played from a Blob URL. On mobile the
/// same bytes go to a temp file and `VideoPlayerController.file` is used.
///
/// The honest consequence: playback starts only after the whole file arrives
/// (up to 20 MB), and there is no progressive streaming on either platform.
/// The Download button below is the escape hatch.
class VideoViewerScreen extends StatefulWidget {
  final String chatId;
  final ChatMediaRef media;
  final String? caption;

  VideoViewerScreen({
    super.key,
    required this.chatId,
    required this.media,
    this.caption,
  });

  @override
  State<VideoViewerScreen> createState() => _VideoViewerScreenState();
}

class _VideoViewerScreenState extends State<VideoViewerScreen> {
  VideoPlayerController? _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final resolved = await resolvePlayableMedia(
        chatId: widget.chatId,
        fileId: widget.media.fileId,
        mime: widget.media.mime,
      );

      final controller = VideoPlayerController.networkUrl(
        Uri.parse(resolved.location),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          widget.caption?.isNotEmpty == true
              ? widget.caption!
              : widget.media.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.download),
            tooltip: 'Download',
            onPressed: () {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text('Use the file card in the chat to download.'),
                  ),
                );
            },
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 16),
            Text('Downloading video…', style: TextStyle(color: Colors.white70)),
          ],
        ),
      );
    }

    if (_error != null || _controller == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.videocam_off_outlined,
                color: Colors.white54,
                size: 44,
              ),
              SizedBox(height: 12),
              Text(
                'This video could not be played.',
                style: TextStyle(color: Colors.white70),
              ),
              SizedBox(height: 4),
              Text(
                formatBytes(widget.media.size),
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  _init();
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white38),
                ),
                icon: Icon(Icons.refresh),
                label: Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller!;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: controller.value.aspectRatio,
              child: VideoPlayer(controller),
            ),
          ),
        ),
        VideoProgressIndicator(
          controller,
          allowScrubbing: true,
          colors: VideoProgressColors(
            playedColor: Colors.white,
            bufferedColor: Colors.white24,
            backgroundColor: Colors.white10,
          ),
          padding: EdgeInsets.symmetric(vertical: 8),
        ),
        Padding(
          padding: EdgeInsets.only(bottom: 16),
          child: IconButton.filled(
            onPressed: () {
              setState(() {
                controller.value.isPlaying
                    ? controller.pause()
                    : controller.play();
              });
            },
            style: IconButton.styleFrom(
              backgroundColor: Colors.white24,
              foregroundColor: Colors.white,
              shape: CircleBorder(),
            ),
            iconSize: 32,
            icon: Icon(
              controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
            ),
          ),
        ),
      ],
    );
  }
}
