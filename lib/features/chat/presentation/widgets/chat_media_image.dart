import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/media_api.dart';
import '../../models/chat_message.dart';

/// Renders chat media from Telegram, cached exactly like a project image.
///
/// The bytes come from the `telegram-file` Edge Function with the caller's ID
/// token, so the bot token never reaches the client. The function sends
/// `Cache-Control: private, immutable`, which keeps repeat views off the
/// function's invocation budget as well.
class ChatMediaImage extends StatefulWidget {
  final String chatId;
  final ChatMediaRef media;

  /// true -> use thumbFileId (bubble), false -> use fileId (full screen).
  final bool isThumbnail;

  ChatMediaImage({
    super.key,
    required this.chatId,
    required this.media,
    this.isThumbnail = true,
  });

  @override
  State<ChatMediaImage> createState() => _ChatMediaImageState();
}

class _ChatMediaImageState extends State<ChatMediaImage> {
  Uint8List? _bytes;
  bool _loading = true;

  String get _fileId {
    final thumb = widget.media.thumbFileId;
    if (widget.isThumbnail && thumb != null && thumb.isNotEmpty) return thumb;
    return widget.media.fileId;
  }

  String get _cacheKey => mediaCacheKey(widget.chatId, _fileId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ChatMediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The bubble was reused for a different message.
    if (oldWidget.media.fileId != widget.media.fileId ||
        oldWidget.chatId != widget.chatId ||
        oldWidget.isThumbnail != widget.isThumbnail) {
      _bytes = null;
      _loading = true;
      _load();
    }
  }

  Future<void> _load() async {
    final fileId = _fileId;
    if (fileId.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    final cached = MediaBytesCache.get(_cacheKey);
    if (cached != null) {
      if (mounted) {
        setState(() {
          _bytes = cached;
          _loading = false;
        });
      }
      return;
    }

    try {
      final bytes = await fetchTelegramBytes(
        fileId,
        chatId: widget.chatId,
        accept: 'image/*',
      );
      MediaBytesCache.put(_cacheKey, bytes);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ColoredBox(
        color: Color(0xFFE9E7F2),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_bytes != null) {
      return Image.memory(
        _bytes!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => const _BrokenIcon(),
      );
    }

    return ColoredBox(
      color: Color(0xFFE9E7F2),
      child: Center(child: _BrokenIcon()),
    );
  }
}

class _BrokenIcon extends StatelessWidget {
  const _BrokenIcon();

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.broken_image_outlined, color: Colors.white54);
  }
}
