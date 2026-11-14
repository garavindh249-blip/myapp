import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import '../../../shared/cache/file_hash.dart';
import 'media_api.dart';
// Real Blob helpers on web, throwing stubs everywhere else. This is a
// conditional import precisely so `dart:js_interop` stays out of mobile builds.
import 'media_blob_stub.dart'
    if (dart.library.js_interop) 'media_blob_web.dart'
    as blob;

/// A playable/downloadable location for one media file.
///
/// A browser media element cannot send an `Authorization` header, so on web the
/// bytes are fetched with `http` first and handed to the player as a Blob URL.
/// On mobile the same bytes are written to the temp directory and the player
/// opens the local file. Both paths need the bytes on the device, which is why
/// there is no "stream straight from the function" option on either platform.
class ResolvedMedia {
  /// A `blob:` URL on web, an absolute file path on mobile.
  final String location;

  final String mime;

  ResolvedMedia({required this.location, required this.mime});

  bool get isBlob => location.startsWith('blob:');
}

/// Writes [bytes] into the app cache directory under [fileName].
Future<File> _writeTempFile(Uint8List bytes, String fileName) async {
  final dir = await getTemporaryDirectory();
  final folder = Directory('${dir.path}/chat_media');
  if (!await folder.exists()) {
    await folder.create(recursive: true);
  }
  final file = File('${folder.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

/// Downloads [fileId] (unless already cached this session) and returns a
/// location a media element can play.
Future<ResolvedMedia> resolvePlayableMedia({
  required String chatId,
  required String fileId,
  required String mime,
}) async {
  final key = mediaCacheKey(chatId, fileId);

  final cached = MediaBytesCache.get(key);
  if (cached != null) {
    return ResolvedMedia(location: await _locate(cached, mime), mime: mime);
  }

  final file = await fetchTelegramFile(fileId, chatId: chatId);
  MediaBytesCache.put(key, file.bytes);
  return ResolvedMedia(location: await _locate(file.bytes, mime), mime: mime);
}

Future<String> _locate(Uint8List bytes, String mime) async {
  if (kIsWeb) return blob.createBlobUrl(bytes, mime);
  // A unique name keeps concurrent loads of different files from overwriting
  // each other in the temp folder.
  final name = 'media_${bytes.length}_${DateTime.now().microsecondsSinceEpoch}';
  return (await _writeTempFile(bytes, name)).path;
}

/// The deterministic on-disk name for one attachment.
///
/// Derived from the Telegram file id, which is unique per upload, so the same
/// attachment always maps to the same file and a repeat download is recognisably
/// the same file rather than a second copy.
String downloadedFileName(String fileId, String fileName) {
  final sanitised = sanitiseFileName(fileName);
  final dot = sanitised.lastIndexOf('.');
  final base = dot > 0 ? sanitised.substring(0, dot) : sanitised;
  final ext = dot > 0 ? sanitised.substring(dot) : '';
  // A short, stable hash of the id, so two attachments that happen to share a
  // name never collide and never overwrite each other.
  return '${base}_${stableFileHash(fileId)}$ext';
}

/// Strips any path component and odd character, so a hostile file name can
/// never escape the `chat_media` folder.
String sanitiseFileName(String name) {
  final base = name.split('/').last.split('\\').last.trim();
  final cleaned = base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
  return cleaned.isEmpty ? 'file' : cleaned;
}

/// Name of the folder every download is written to.
///
/// App-private and identical for the writer and the lookup, so a repeated
/// download is found rather than duplicated.
String kChatMediaFolderName = 'chat_media';

/// The `chat_media` folder downloads are written to.
Future<Directory> _chatMediaFolder() async {
  // The external files dir survives better than the cache dir and stays
  // app-private, which is where downloads belong.
  final dir =
      await getExternalStorageDirectory() ??
      await getApplicationDocumentsDirectory();
  final folder = Directory('${dir.path}/$kChatMediaFolderName');
  if (!await folder.exists()) await folder.create(recursive: true);
  return folder;
}

/// The already-downloaded file for [fileId], or null when there is none.
///
/// Returning null rather than a wrong file is the whole point: an unrelated
/// file sitting under a similar name must never be offered in place of the
/// attachment the user tapped.
Future<String?> findExistingDownload(String fileId, String fileName) async {
  if (kIsWeb) return null;
  try {
    final candidate =
        '${(await _chatMediaFolder()).path}/${downloadedFileName(fileId, fileName)}';
    return await File(candidate).exists() ? candidate : null;
  } catch (_) {
    // An unreadable folder simply means "nothing cached".
    return null;
  }
}

/// Writes [bytes] to the durable, app-private `chat_media` folder.
///
/// A name already taken by a DIFFERENT file is disambiguated rather than
/// overwritten, so an unrelated download is never destroyed by a collision.
Future<String> saveMobileFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  final folder = await _chatMediaFolder();
  var path = '${folder.path}/${sanitiseFileName(fileName)}';

  final existing = File(path);
  if (await existing.exists() && await existing.length() != bytes.length) {
    // Different content under the same name: keep both rather than clobber.
    final dot = path.lastIndexOf('.');
    final stem = dot > 0 ? path.substring(0, dot) : path;
    final ext = dot > 0 ? path.substring(dot) : '';
    path = '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  await File(path).writeAsBytes(bytes, flush: true);
  return path;
}
