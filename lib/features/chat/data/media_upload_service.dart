import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
// `cross_file` is used only for XFile, which arrives transitively through
// image_picker / file_picker. Imported from http's own dependency graph rather
// than added to pubspec, because nothing else in the app needs it directly.
import 'package:image_picker/image_picker.dart' show XFile;

import '../../collection/repository/image_pipeline.dart';
import '../models/chat_message.dart';
import 'media_api.dart';

/// Result of one successful upload to `telegram-upload?purpose=chat`.
class UploadedMedia {
  final String fileId;
  final String fileName;

  /// Always derived from the allow-listed extension inside the function, so a
  /// client can never persist an arbitrary mime string.
  final String mime;

  final int size;

  UploadedMedia({
    required this.fileId,
    required this.fileName,
    required this.mime,
    required this.size,
  });
}

/// Progress callback for one upload: 0..1.
typedef UploadProgress = void Function(double fraction);

/// Rejects anything over the shared 20 MB cap BEFORE a single byte is sent.
void enforceSizeLimit(int bytes) {
  if (bytes > kMaxChatMediaBytes) {
    throw MediaException(kChatFileTooLargeMessage);
  }
  if (bytes <= 0) throw MediaException('This file is empty.');
}

/// Uploads one already-compressed chat image and its thumbnail.
///
/// Two function calls (full image, then thumbnail); [onProgress] covers both as
/// a single 0..1 bar weighted by byte count.
Future<ChatMediaRef> uploadChatImage({
  required String chatId,
  required Uint8List full,
  required Uint8List thumb,
  required String baseName,
  UploadProgress? onProgress,
}) async {
  enforceSizeLimit(full.length);
  enforceSizeLimit(thumb.length);

  final total = full.length + thumb.length;
  var sent = 0;

  final fullUpload = await _postFile(
    chatId: chatId,
    bytes: full,
    fileName: _jpegName(baseName),
    onProgress: onProgress == null
        ? null
        : (fraction) => onProgress(fraction * (full.length / total)),
  );
  sent += full.length;

  final thumbUpload = await _postFile(
    chatId: chatId,
    bytes: thumb,
    fileName: _jpegName('${baseName}_thumb'),
    onProgress: onProgress == null
        ? null
        : (fraction) => onProgress((sent + (thumb.length * fraction)) / total),
  );

  return ChatMediaRef(
    fileId: fullUpload.fileId,
    thumbFileId: thumbUpload.fileId,
    fileName: fullUpload.fileName,
    mime: fullUpload.mime,
    size: fullUpload.size,
  );
}

/// Uploads a voice note, a video or a document as-is.
Future<ChatMediaRef> uploadChatFile({
  required String chatId,
  required Uint8List bytes,
  required String fileName,
  String? mimeOverride,
  int? durationMs,
  UploadProgress? onProgress,
}) async {
  enforceSizeLimit(bytes.length);

  final upload = await _postFile(
    chatId: chatId,
    bytes: bytes,
    fileName: fileName,
    mimeOverride: mimeOverride,
    onProgress: onProgress,
  );

  return ChatMediaRef(
    fileId: upload.fileId,
    fileName: upload.fileName,
    mime: upload.mime,
    size: upload.size,
    durationMs: durationMs,
  );
}

/// Resizes one picked image into the full + thumbnail pair used by the chat
/// bubbles, reusing the existing project-image pipeline.
Future<({Uint8List full, Uint8List thumb})> prepareChatImage(
  Uint8List raw,
) async {
  final full = await resizeAndCompressAsync(raw, kChatImageOptions);
  final thumb = await resizeAndCompressAsync(full, kChatThumbOptions);
  return (full: full, thumb: thumb);
}

/// Turns `IMG_1234.heic` into `IMG_1234`, so the JPEG extension can be applied.
String _baseName(String name) {
  final slash = name.lastIndexOf('/');
  final file = slash >= 0 ? name.substring(slash + 1) : name;
  final dot = file.lastIndexOf('.');
  return dot > 0 ? file.substring(0, dot) : file;
}

String _jpegName(String name) {
  final base = _baseName(name);
  final safe = base.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  return '${safe.isEmpty ? 'image' : safe}.jpg';
}

Future<UploadedMedia> _postFile({
  required String chatId,
  required Uint8List bytes,
  required String fileName,
  String? mimeOverride,
  UploadProgress? onProgress,
}) async {
  final token = await chatIdToken();
  if (token.isEmpty) {
    throw MediaException('You must be signed in to send media.');
  }

  final request =
      http.MultipartRequest(
          'POST',
          Uri.parse('$kChatFunctionsBaseUrl/telegram-upload'),
        )
        ..headers['Authorization'] = 'Bearer $token'
        ..fields['purpose'] = 'chat'
        ..fields['chatId'] = chatId;

  if (mimeOverride != null) {
    request.headers['X-Client-Mime'] = mimeOverride;
  }

  request.files.add(
    http.MultipartFile.fromBytes('file', bytes, filename: fileName),
  );

  final streamed = await _sendWithProgress(request, onProgress);
  final response = await http.Response.fromStream(streamed);

  if (response.statusCode != 200) {
    throw MediaException(
      _friendlyUploadError(response.statusCode, response.body),
      statusCode: response.statusCode,
    );
  }

  final data = jsonDecode(response.body) as Map<String, dynamic>;
  final fileId = data['fileId'] as String?;
  if (fileId == null || fileId.isEmpty) {
    throw MediaException('The upload did not return a file reference.');
  }

  return UploadedMedia(
    fileId: fileId,
    fileName: (data['fileName'] as String?)?.isNotEmpty == true
        ? data['fileName'] as String
        : fileName,
    mime: (data['mime'] as String?)?.isNotEmpty == true
        ? data['mime'] as String
        : (mimeOverride ?? 'application/octet-stream'),
    size: (data['size'] as num?)?.toInt() ?? bytes.length,
  );
}

/// Drives [request] and reports upload progress where the platform allows it.
///
/// On mobile `http` streams the multipart body, so the chunk counts are real
/// bytes on the wire. On web the browser buffers the body itself and exposes no
/// byte-level feedback, so the bar jumps to complete once the request is sent.
/// Either way the pending bubble shows activity instead of a dead spinner.
Future<http.StreamedResponse> _sendWithProgress(
  http.MultipartRequest request,
  UploadProgress? onProgress,
) async {
  final progress = onProgress;
  if (progress == null || kIsWeb) {
    progress?.call(0.1);
    final streamed = await request.send();
    progress?.call(1);
    return streamed;
  }

  final tracked =
      _ProgressMultipartRequest(
          request.method,
          request.url,
          onProgress: progress,
        )
        ..headers.addAll(request.headers)
        ..fields.addAll(request.fields)
        ..files.addAll(request.files);

  final streamed = await tracked.send();
  progress(1);
  return streamed;
}

/// A MultipartRequest that reports how many body bytes it has emitted.
///
/// `finalize()` is a method on `http.BaseRequest`, so progress cannot be added
/// by reassigning it on an existing request: this subclass overrides it and
/// counts the chunks of the finalized stream instead.
class _ProgressMultipartRequest extends http.MultipartRequest {
  _ProgressMultipartRequest(
    super.method,
    super.url, {
    required this.onProgress,
  });

  final UploadProgress onProgress;

  var _sent = 0;

  @override
  http.ByteStream finalize() {
    final stream = super.finalize();
    final total = contentLength;

    return http.ByteStream(
      stream.transform(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (chunk, sink) {
            _sent += chunk.length;
            if (total > 0) onProgress((_sent / total).clamp(0.0, 1.0));
            sink.add(chunk);
          },
        ),
      ),
    );
  }
}

/// Turns a function error body into something a student can act on.
String _friendlyUploadError(int status, String body) {
  String serverMessage = '';
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map && decoded['error'] is String) {
      serverMessage = decoded['error'] as String;
    }
  } catch (_) {
    // Not JSON: fall through to the generic messages below.
  }

  if (status == 401) {
    return 'Your session expired. Please sign in again.';
  }
  if (status == 403) {
    return 'You cannot send this file to this chat.';
  }
  if (status == 413 || status == 400) {
    if (serverMessage.toLowerCase().contains('20 mb')) {
      return kChatFileTooLargeMessage;
    }
    if (serverMessage.contains('not allowed')) {
      return 'That file type cannot be sent in chat.';
    }
    if (serverMessage.contains('Too many uploads')) {
      return 'You are sending files too quickly. Please wait a minute.';
    }
    return serverMessage.isEmpty
        ? 'That file could not be sent.'
        : serverMessage;
  }
  if (status == 429) {
    return 'You are sending files too quickly. Please wait a minute.';
  }
  if (status == 502) return 'The file service is busy. Please try again.';

  return 'Upload failed. Please check your connection and try again.';
}

/// Reads a picked file (local path on mobile, blob: URL on web) into bytes.
///
/// `cross_file`'s XFile already handles both platforms, so callers never need
/// to branch on `kIsWeb` to read a file.
Future<Uint8List> readPickedFile(String source) => XFile(source).readAsBytes();
