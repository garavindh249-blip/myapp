import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Shared media for one chat, opened from the chat header menu on both sides.

import '../../../../core/theme/app_theme.dart';
import '../../models/chat_message.dart';
import '../../models/chat_summary.dart';
import '../../providers/chat_providers.dart';
import '../../utils/chat_time.dart';
import '../widgets/chat_media_image.dart';
import '../widgets/file_message_bubble.dart';
import '../widgets/voice_message_bubble.dart';
import 'image_viewer_screen.dart';
import 'video_viewer_screen.dart';

/// Every attachment in one chat, grouped as Photos / Videos / Voice / Files,
/// newest first. Reachable from the chat header menu on both sides.
///
/// On the owner's side the student's name, college and department appear at the
/// top, so a shared file is always seen next to who sent it.
class SharedMediaScreen extends ConsumerStatefulWidget {
  final String chatId;

  /// Shown on the owner's screen; ignored for the student's own chat.
  final ChatSummary? chat;

  SharedMediaScreen({super.key, required this.chatId, this.chat});

  @override
  ConsumerState<SharedMediaScreen> createState() => _SharedMediaScreenState();
}

class _SharedMediaScreenState extends ConsumerState<SharedMediaScreen> {
  static const int _pageSize = 100;

  /// Hard ceiling so a very long conversation cannot walk thousands of docs.
  static const int _maxMessages = 500;

  final List<ChatMessage> _messages = [];
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFirstPage();
  }

  Future<void> _loadFirstPage() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(chatRepositoryProvider)
          .fetchMediaMessages(widget.chatId, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(page);
        _cursor = null;
        _hasMore = page.isNotEmpty;
        _loading = false;
      });
      if (page.isNotEmpty) _rememberCursor();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// The repository filters to media messages, so the cursor for the NEXT page
  /// comes from the repository's own single-orderBy query.
  Future<void> _rememberCursor() async {
    try {
      final cursor = await ref
          .read(chatRepositoryProvider)
          .latestMessageCursor(widget.chatId, limit: _pageSize);
      if (cursor != null && mounted) setState(() => _cursor = cursor);
    } catch (_) {
      // A missing cursor simply means there is no "load more".
    }
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (_loadingMore || cursor == null || !_hasMore) return;
    if (_messages.length >= _maxMessages) {
      setState(() => _hasMore = false);
      return;
    }

    setState(() => _loadingMore = true);
    try {
      final page = await ref
          .read(chatRepositoryProvider)
          .fetchMediaMessages(widget.chatId, before: cursor, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _messages.addAll(page);
        _hasMore = page.isNotEmpty;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  List<ChatMessage> _ofType(ChatMessageType type) =>
      _messages.where((m) => m.type == type && m.media != null).toList();

  @override
  Widget build(BuildContext context) {
    final photos = _ofType(ChatMessageType.image);
    final videos = _ofType(ChatMessageType.video);
    final voices = _ofType(ChatMessageType.voice);
    final files = _ofType(ChatMessageType.file);

    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: true,
        title: Text(
          'Shared media and files',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
      ),
      body: Column(
        children: [
          if (widget.chat != null) _IdentityCard(chat: widget.chat!),
          Expanded(child: _buildBody(photos, videos, voices, files)),
        ],
      ),
    );
  }

  Widget _buildBody(
    List<ChatMessage> photos,
    List<ChatMessage> videos,
    List<ChatMessage> voices,
    List<ChatMessage> files,
  ) {
    if (_loading) {
      return Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off,
                size: 44,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              SizedBox(height: 12),
              Text(
                'Could not load shared media.',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loadFirstPage,
                icon: Icon(Icons.refresh),
                label: Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_messages.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No photos, videos, voice messages or files in this chat yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.only(bottom: 24),
      children: [
        if (photos.isNotEmpty) ...[
          _SectionHeader(label: 'Photos', count: photos.length),
          _PhotoGrid(chatId: widget.chatId, photos: photos),
        ],
        if (videos.isNotEmpty) ...[
          _SectionHeader(label: 'Videos', count: videos.length),
          ...videos.map((m) => _VideoTile(chatId: widget.chatId, message: m)),
        ],
        if (voices.isNotEmpty) ...[
          _SectionHeader(label: 'Voice', count: voices.length),
          ...voices.map(
            (m) => VoiceMediaRow(
              chatId: widget.chatId,
              media: m.media!,
              subtitle: ChatTime.clock(m.createdAt.toLocal()),
            ),
          ),
        ],
        if (files.isNotEmpty) ...[
          _SectionHeader(label: 'Files', count: files.length),
          ...files.map(
            (m) => FileMediaRow(
              chatId: widget.chatId,
              media: m.media!,
              subtitle: ChatTime.clock(m.createdAt.toLocal()),
            ),
          ),
        ],
        SizedBox(height: 16),
        Center(
          child: Text(
            _messages.length >= _maxMessages
                ? 'Showing media from the most recent $_maxMessages messages.'
                : 'Showing the newest ${_messages.length} shared '
                      'item${_messages.length == 1 ? '' : 's'}.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        if (_hasMore && _messages.length < _maxMessages)
          Center(
            child: Padding(
              padding: EdgeInsets.only(top: 12),
              child: _loadingMore
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : OutlinedButton(
                      onPressed: _loadMore,
                      child: Text('Load older media'),
                    ),
            ),
          ),
      ],
    );
  }
}

class _IdentityCard extends StatelessWidget {
  final ChatSummary chat;

  const _IdentityCard({required this.chat});

  @override
  Widget build(BuildContext context) {
    final name = chat.studentName.isEmpty ? 'Student' : chat.studentName;
    return Container(
      width: double.infinity,
      color: AppTheme.primary.withValues(alpha: 0.06),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          SizedBox(height: 2),
          Text(
            [
              chat.college,
              chat.department,
            ].where((s) => s.isNotEmpty).join(' · '),
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;
  final int count;

  const _SectionHeader({required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 20, 16, 10),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _PhotoGrid extends StatelessWidget {
  final String chatId;
  final List<ChatMessage> photos;

  const _PhotoGrid({required this.chatId, required this.photos});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final crossAxisCount = w >= 1200 ? 6 : w >= 900 ? 5 : w >= 600 ? 4 : 3;
        return GridView.builder(
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: 12),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemCount: photos.length,
          itemBuilder: (context, index) {
            final message = photos[index];
            return GestureDetector(
              onTap: () => _openImage(context, message),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ChatMediaImage(chatId: chatId, media: message.media!),
              ),
            );
          },
        );
      },
    );
  }

  void _openImage(BuildContext context, ChatMessage message) {
    final media = message.media;
    if (media == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ImageViewerScreen(
          chatId: chatId,
          media: media,
          caption: message.text,
        ),
      ),
    );
  }
}

class _VideoTile extends StatelessWidget {
  final String chatId;
  final ChatMessage message;

  const _VideoTile({required this.chatId, required this.message});

  @override
  Widget build(BuildContext context) {
    final media = message.media!;
    return ListTile(
      leading: Container(
        width: 56,
        height: 40,
        decoration: BoxDecoration(
          color: Color(0xFF2B2A38),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.play_circle_fill, color: Colors.white70),
      ),
      title: Text('Video'),
      subtitle: Text(
        [
          if (media.durationMs != null) _duration(media.durationMs!),
          formatBytes(media.size),
        ].join(' · '),
      ),
      trailing: IconButton(
        icon: Icon(Icons.play_circle_outline),
        tooltip: 'Play',
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VideoViewerScreen(
                chatId: chatId,
                media: media,
                caption: message.text,
              ),
            ),
          );
        },
      ),
    );
  }

  String _duration(int ms) {
    final total = (ms / 1000).floor();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }
}
