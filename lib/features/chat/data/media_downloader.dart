import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../models/chat_message.dart';
import 'media_api.dart';
import 'media_source.dart';
import 'media_blob_stub.dart'
    if (dart.library.js_interop) 'media_blob_web.dart'
    as blob;

/// Progress of one transfer, reported as 0..1.
typedef DownloadProgress = void Function(double fraction);

/// What a completed download produced.
///
/// A ZIP or RAR usually has no installed viewer, which is NOT a failure: the
/// bytes are safely on the device and can still be shared or opened by whatever
/// app the user picks. Reporting that as an error is what made a successful
/// download look broken, so the two outcomes are now distinct values.
class DownloadResult {
  /// Where the bytes landed. Null on the web, where the browser owns the file.
  final String? path;

  /// True when a system viewer actually opened the file.
  final bool opened;

  /// A user-facing sentence for the "saved but not opened" case, else null.
  final String? notice;

  DownloadResult({this.path, this.opened = false, this.notice});

  bool get savedLocally => path != null;
}

/// Downloads a chat attachment and hands it to the platform.
///
///  * web    — triggers a normal browser download; the user chooses the folder.
///  * mobile — writes into the app-private `chat_media` folder and opens it with
///             the system viewer.
///
/// A file that is already present in that folder is reused instead of being
/// fetched again. Nothing is written outside the app sandbox or the user's
/// chosen downloads folder. Throws [MediaException] with a user-facing message
/// on a genuine failure.
Future<DownloadResult> downloadChatMedia({
  required String chatId,
  required ChatMediaRef media,
  DownloadProgress? onProgress,
}) async {
  // Reuse: an existing file of the right name is the same attachment, because
  // the name is derived from the Telegram file id and a chat only ever keeps
  // one file per id. Anything that does NOT match is left alone.
  final existing = await findExistingDownload(media.fileId, media.fileName);
  if (existing != null) {
    onProgress?.call(1);
    return _openExisting(existing);
  }

  final file = await fetchTelegramFile(
    media.fileId,
    chatId: chatId,
    onProgress: onProgress,
  );
  onProgress?.call(1);

  if (kIsWeb) {
    blob.triggerBrowserDownload(
      file.bytes,
      file.info.fileName.isEmpty ? media.fileName : file.info.fileName,
      file.info.mime,
    );
    return DownloadResult();
  }

  final location = await saveMobileFile(
    bytes: file.bytes,
    fileName: file.info.fileName.isEmpty ? media.fileName : file.info.fileName,
  );
  return _openExisting(location);
}

/// Opens an already-saved file, reporting a missing viewer as a notice.
Future<DownloadResult> _openExisting(String path) async {
  final result = await OpenFilex.open(path);
  if (result.type == ResultType.done) {
    return DownloadResult(path: path, opened: true);
  }
  return DownloadResult(
    path: path,
    opened: false,
    notice:
        'Saved to the app folder. No app here can preview this file — '
        'use Share to send it somewhere it can be opened.',
  );
}

/// Opens a file that was already downloaded, for the bubble's Open action.
Future<void> openSavedFile(String path) async {
  if (kIsWeb) {
    throw MediaException(
      'Downloads are handled by the browser. Use Share instead.',
    );
  }
  final file = File(path);
  if (!await file.exists()) {
    throw MediaException('That file is no longer on this device.');
  }
  final result = await OpenFilex.open(path);
  if (result.type != ResultType.done) {
    throw MediaException(
      'No app on this device can open that file type.',
    );
  }
}

/// Shares a file that was already downloaded, for the bubble's Share action.
///
/// Uses the platform share sheet, so the user chooses where the file goes and
/// nothing is uploaded by the app itself.
Future<void> shareSavedFile(String path) async {
  if (kIsWeb) {
    throw MediaException('Sharing is not available in the browser.');
  }
  final file = File(path);
  if (!await file.exists()) {
    throw MediaException('That file is no longer on this device.');
  }
  await SharePlus.instance.share(ShareParams(files: [XFile(path)]));
}
