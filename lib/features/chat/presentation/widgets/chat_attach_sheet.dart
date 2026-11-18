import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../data/chat_media_picker.dart';
import '../../data/media_api.dart';
import '../../models/chat_message.dart';

/// Bottom sheet behind the paperclip: Photo, Camera (mobile only), Video, File.
///
/// Returns the attachments the user chose, or null when dismissed.
class ChatAttachSheet extends StatefulWidget {
  ChatAttachSheet({super.key});

  @override
  State<ChatAttachSheet> createState() => _ChatAttachSheetState();
}

class _ChatAttachSheetState extends State<ChatAttachSheet> {
  final ChatMediaPicker _picker = ChatMediaPicker();

  /// Which row is currently working, so only that tile shows a spinner.
  String? _busy;

  Future<void> _run(
    String key,
    Future<List<ChatAttachment>> Function() action,
  ) async {
    setState(() => _busy = key);
    try {
      final picked = await action();
      if (!mounted) return;
      Navigator.of(context).pop(picked);
    } on MediaException catch (e) {
      _toast(e.message);
    } on AttachmentError catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('That could not be opened. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(height: 16),
            Row(
              children: [
                _Tile(
                  icon: Icons.photo_library_outlined,
                  label: 'Photo',
                  busy: _busy == 'photo',
                  onTap: _busy != null
                      ? null
                      : () => _run('photo', () => _picker.pickPhotos()),
                ),
                if (_picker.canUseCamera)
                  _Tile(
                    icon: Icons.photo_camera_outlined,
                    label: 'Camera',
                    busy: _busy == 'camera',
                    onTap: _busy != null
                        ? null
                        : () => _run('camera', _picker.takePhoto),
                  ),
                _Tile(
                  icon: Icons.videocam_outlined,
                  label: 'Video',
                  busy: _busy == 'video',
                  onTap: _busy != null
                      ? null
                      : () => _run('video', _picker.pickVideo),
                ),
                _Tile(
                  icon: Icons.insert_drive_file_outlined,
                  label: 'File',
                  busy: _busy == 'file',
                  onTap: _busy != null
                      ? null
                      : () => _run('file', _picker.pickFiles),
                ),
              ],
            ),
            SizedBox(height: 6),
            Text(
              'Files up to ${formatBytes(kMaxChatMediaBytes)}',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool busy;
  final VoidCallback? onTap;

  const _Tile({
    required this.icon,
    required this.label,
    required this.busy,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              SizedBox(
                width: 52,
                height: 52,
                child: busy
                    ? Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Icon(
                          icon,
                          color: Theme.of(context).colorScheme.primary,
                          size: 26,
                        ),
                      ),
              ),
              SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bytes of the picked photos, ready for the resize step.
typedef AttachmentList = List<ChatAttachment>;

/// Marker so the sheet result can be distinguished from an empty pick.
bool hasAttachments(AttachmentList? list) => list != null && list.isNotEmpty;

/// Images render locally while uploading; kept here so the optimistic bubble
/// does not need to know how to decode bytes.
Uint8List? previewBytesFor(ChatAttachment attachment) =>
    attachment.bytes.isEmpty ? null : attachment.bytes;

/// Camera is unavailable on web; kept as a named constant for the sheet.
bool get cameraSupported => !kIsWeb;

/// Message type a picked file should become.
ChatMessageType messageTypeFor(ChatAttachment attachment) {
  final name = attachment.name.toLowerCase();
  if (name.endsWith('.jpg') ||
      name.endsWith('.jpeg') ||
      name.endsWith('.png') ||
      name.endsWith('.webp')) {
    return ChatMessageType.image;
  }
  if (name.endsWith('.mp4') ||
      name.endsWith('.mov') ||
      name.endsWith('.webm')) {
    return ChatMessageType.video;
  }
  return ChatMessageType.file;
}
