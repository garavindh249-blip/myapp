import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart' as picker;

import 'media_upload_service.dart';

/// Extensions the "File" row offers. This mirrors the Edge Function
/// allow-list exactly; anything not here is rejected server-side as well.
List<String> kChatFileExtensions = [
  'zip',
  'rar',
  '7z',
  'pdf',
  'doc',
  'docx',
  'ppt',
  'pptx',
  'xls',
  'xlsx',
  'txt',
];

/// One file the user chose, already read into memory and size-checked.
class ChatAttachment {
  final String name;
  final Uint8List bytes;

  ChatAttachment({required this.name, required this.bytes});
}

/// Raised when the user picked something that cannot be sent.
class AttachmentError implements Exception {
  final String message;
  AttachmentError(this.message);
}

/// All pickers in one place, so the sheet never talks to plugins directly.
///
/// Returns an empty list when the user cancels, and throws [AttachmentError]
/// with a message worth showing when a file is the wrong type or too big.
class ChatMediaPicker {
  final picker.ImagePicker _images = picker.ImagePicker();

  /// Photo gallery, optionally many at once.
  Future<List<ChatAttachment>> pickPhotos({bool multiple = true}) async {
    final picked = multiple
        ? await _images.pickMultiImage(limit: 10)
        : [await _images.pickImage(source: picker.ImageSource.gallery)];
    return _readAll(picked.whereType<picker.XFile>());
  }

  /// Camera capture. Mobile only; the sheet hides the row on web.
  Future<List<ChatAttachment>> takePhoto() async {
    final shot = await _images.pickImage(
      source: picker.ImageSource.camera,
      // Videos are picked separately, so force the still-image path.
      maxWidth: 2400,
      imageQuality: 92,
    );
    if (shot == null) return [];
    return _readAll([shot]);
  }

  /// Video from the gallery or camera roll.
  Future<List<ChatAttachment>> pickVideo() async {
    final clip = await _images.pickVideo(
      source: picker.ImageSource.gallery,
      maxDuration: Duration(minutes: 5),
    );
    if (clip == null) return [];
    return _readAll([clip]);
  }

  /// A document (.zip, .pdf, .doc, ...) from the system file browser.
  ///
  /// `pickFiles` returns a plain list (empty when the user cancels) and takes
  /// no `allowMultiple` flag: multiple is the default for this API.
  Future<List<ChatAttachment>> pickFiles() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kChatFileExtensions,
    );
    if (files.isEmpty) return [];

    final out = <ChatAttachment>[];
    for (final file in files) {
      // lengthSync is what the native picker already reported; the await is
      // only needed when it did not (e.g. a failed disk read).
      final length = file.lengthSync() ?? await file.length();
      if (length != null) enforceSizeLimit(length);

      final bytes = await file.readAsBytes();
      enforceSizeLimit(bytes.length);
      out.add(ChatAttachment(name: file.name, bytes: bytes));
    }
    return out;
  }

  Future<List<ChatAttachment>> _readAll(Iterable<picker.XFile> files) async {
    final out = <ChatAttachment>[];
    for (final file in files) {
      final bytes = await readPickedFile(file.path);
      // Photos are resized before upload, but an absurdly large original is
      // still rejected here so the user learns immediately rather than after a
      // slow resize.
      enforceSizeLimit(bytes.length);
      out.add(ChatAttachment(name: file.name, bytes: bytes));
    }
    return out;
  }

  /// True when the camera row should be offered.
  bool get canUseCamera => !kIsWeb;

  /// Nothing native is held open, so there is nothing to release.
  void dispose() {}
}
