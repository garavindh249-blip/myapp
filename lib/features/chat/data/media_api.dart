import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../../../shared/cache/lru_cache.dart';

/// Base URL of the deployed Supabase Edge Functions.
///
/// Defined once here and re-exported, so the existing collection widgets keep
/// importing it from their own file (unchanged) while chat media can import it
/// from the chat feature without reaching across features.
String kChatFunctionsBaseUrl =
    'https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1';

/// Thrown for any problem the user should see a friendly message for.
class MediaException implements Exception {
  final String message;
  final int? statusCode;

  MediaException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// A fresh Firebase ID token for the signed-in user (empty when signed out).
Future<String> chatIdToken() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return '';
  return (await user.getIdToken()) ?? '';
}

/// Bytes for one Telegram file, streamed through the `telegram-file` Edge
/// Function with the caller's ID token.
///
/// [chatId] is required for chat media and omitted for project media, which is
/// what tells the function which permission check to run.
Future<Uint8List> fetchTelegramBytes(
  String fileId, {
  String? chatId,
  String accept = '*/*',
}) async {
  if (fileId.isEmpty) throw MediaException('Missing file reference.');

  final token = await chatIdToken();
  final query = <String, String>{'fileId': fileId};
  if (chatId != null && chatId.isNotEmpty) query['chatId'] = chatId;

  final uri = Uri.parse(
    '$kChatFunctionsBaseUrl/telegram-file',
  ).replace(queryParameters: query);

  final response = await http.get(
    uri,
    headers: {'Authorization': 'Bearer $token', 'Accept': accept},
  );

  if (response.statusCode == 200) return response.bodyBytes;
  if (response.statusCode == 401) {
    throw MediaException('Your session expired. Please sign in again.');
  }
  if (response.statusCode == 403) {
    throw MediaException('You do not have access to this file.');
  }
  throw MediaException(
    'Could not load this file (${response.statusCode}).',
    statusCode: response.statusCode,
  );
}

/// Decoded metadata of a fetched media file, used by the download/open flows.
class MediaFileInfo {
  final String fileName;
  final String mime;
  final int size;

  MediaFileInfo({
    required this.fileName,
    required this.mime,
    required this.size,
  });

  /// Falls back to the id when Telegram does not report a usable name.
  factory MediaFileInfo.fromResponse(http.Response response, String fileId) {
    return MediaFileInfo.fromHeaders(
      response.headers,
      fileId,
      size: response.bodyBytes.length,
    );
  }

  /// Same parsing, for a streamed response whose headers arrive before the body
  /// is read. Keeping one implementation means a streamed download names a file
  /// exactly like a buffered one.
  factory MediaFileInfo.fromHeaders(
    Map<String, String> headers,
    String fileId, {
    required int size,
  }) {
    String mime = headers['content-type'] ?? '';
    if (mime.contains(';')) mime = mime.split(';').first;
    mime = mime.trim().toLowerCase();

    final disposition = headers['content-disposition'] ?? '';
    final match = RegExp('filename="?([^";]+)"?').firstMatch(disposition);
    var name = match?.group(1) ?? '';

    if (name.isEmpty || name == 'file') name = _nameFromMime(mime, fileId);

    return MediaFileInfo(
      fileName: _sanitise(name),
      mime: mime.isEmpty ? 'application/octet-stream' : mime,
      size: size,
    );
  }

  static String _nameFromMime(String mime, String fileId) {
    const byMime = {
      'image/jpeg': 'photo.jpg',
      'image/png': 'photo.png',
      'image/webp': 'photo.webp',
      'video/mp4': 'video.mp4',
      'video/quicktime': 'video.mov',
      'video/webm': 'video.webm',
      'audio/mp4': 'voice.m4a',
      'audio/aac': 'voice.aac',
      'audio/mpeg': 'voice.mp3',
      'audio/ogg': 'voice.ogg',
      'audio/webm': 'voice.webm',
      'audio/wav': 'voice.wav',
      'application/zip': 'file.zip',
      'application/vnd.rar': 'file.rar',
      'application/x-7z-compressed': 'file.7z',
      'application/pdf': 'file.pdf',
      'text/plain': 'file.txt',
    };
    return byMime[mime] ?? 'file_$fileId';
  }

  /// Strips any path component so a malicious name cannot escape the
  /// downloads directory on mobile or the suggested filename on web.
  static String _sanitise(String name) {
    final base = name.split('/').last.split('\\').last.trim();
    final cleaned = base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
    return cleaned.isEmpty ? 'file' : cleaned;
  }
}

/// Fetch a media file and return both its bytes and metadata.
///
/// [onProgress] is called with 0..1 as the body arrives, so a download button
/// can show real progress instead of an indefinite spinner. When the response
/// carries no `Content-Length` the callback still fires at 1, and callers that
/// pass null simply get the previous behaviour.
Future<({Uint8List bytes, MediaFileInfo info})> fetchTelegramFile(
  String fileId, {
  String? chatId,
  void Function(double fraction)? onProgress,
}) async {
  final token = await chatIdToken();
  final query = <String, String>{'fileId': fileId};
  if (chatId != null && chatId.isNotEmpty) query['chatId'] = chatId;

  final uri = Uri.parse(
    '$kChatFunctionsBaseUrl/telegram-file',
  ).replace(queryParameters: query);

  // A plain `http.get` cannot report progress, so the body is streamed. This
  // mirrors the upload path, which already does exactly this.
  final client = http.Client();
  final request = http.Request('GET', uri)
    ..headers['Authorization'] = 'Bearer $token';

  http.StreamedResponse streamed;
  try {
    streamed = await client.send(request);
  } catch (_) {
    client.close();
    throw MediaException('Could not reach the server. Check your connection.');
  }

  if (streamed.statusCode != 200) {
    client.close();
    throw MediaException(
      'Could not load this file (${streamed.statusCode}).',
      statusCode: streamed.statusCode,
    );
  }

  final total = streamed.contentLength;
  final builder = BytesBuilder(copy: false);
  var received = 0;

  try {
    await for (final chunk in streamed.stream) {
      builder.add(chunk);
      received += chunk.length;
      if (onProgress != null) {
        onProgress(
          total != null && total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0,
        );
      }
    }
  } catch (_) {
    throw MediaException('The download was interrupted. Please try again.');
  } finally {
    client.close();
  }

  final body = builder.takeBytes();
  final info = MediaFileInfo.fromHeaders(
    streamed.headers,
    fileId,
    size: body.length,
  );

  return (bytes: body, info: info);
}

/// Shared byte cache for chat media.
///
/// The function sends `Cache-Control: private, immutable`, so a second view of
/// the same file is free both for the user's data and for the 500k/month
/// invocation budget. Only a handful of entries are kept: images live in the
/// existing [LruImageCache], and audio/video are downloaded on demand.
class MediaBytesCache {
  MediaBytesCache._();

  static final LruImageCache _cache = LruImageCache(maxItems: 12);

  static Uint8List? get(String key) => _cache.get(key);

  static void put(String key, Uint8List bytes) => _cache.put(key, bytes);
}

/// Cache key that includes the chat, so two chats can never collide on an id.
String mediaCacheKey(String chatId, String fileId) => '${chatId}_$fileId';

/// Base64 helper used by the optimistic image bubble only (small data).
Uint8List base64Bytes(String value) => base64Decode(value);

bool get isChatMediaWeb => kIsWeb;
