import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'payment_api.dart';
import 'browser_download_stub.dart'
    if (dart.library.js_interop) 'browser_download_web.dart'
    as browser_download;

/// Name of the folder purchased projects are written to.
///
/// The spec for this feature is an app-accessible folder named exactly
/// "Student Project", containing a file named exactly "index.zip".
String kStudentProjectFolderName = 'Student Project';

/// The archive's file name. Fixed, not derived from the project title, so a
/// re-download always overwrites the same file instead of accumulating copies.
String kProjectArchiveFileName = 'index.zip';

/// MIME type for the share sheet.
///
/// Sending the correct type is what lets a receiving app (or the Files
/// provider) recognise the payload as an archive rather than as text.
String kZipMimeType = 'application/zip';

/// A project that has been downloaded to this device.
class DownloadedProject {
  /// Absolute path to the canonical app-private `index.zip`.
  ///
  /// This is the file Share and Open use. It is written on every platform that
  /// has a filesystem, and it is the copy the app can always read back, which
  /// is why it — not the user-chosen location — is the reliable handle.
  final String path;
  final String projectId;
  final String projectTitle;
  final int sizeBytes;
  final DateTime downloadedAt;

  /// Where the user chose to save a copy via the Android save-location picker,
  /// when they used it. Purely informational: the SAF content URI is NOT a
  /// reliable Share/Open handle (its authority is not stable across restarts),
  /// so [path] is used for those actions instead.
  final String? savedLocation;

  DownloadedProject({
    required this.path,
    required this.projectId,
    required this.projectTitle,
    required this.sizeBytes,
    required this.downloadedAt,
    this.savedLocation,
  });

  String get fileName => kProjectArchiveFileName;

  /// True when the bytes were written to a real file on this device.
  ///
  /// False on the web, where the browser owns the download destination and
  /// there is no app-visible path to open or share.
  bool get isLocalFile => path.isNotEmpty;
}

/// Raised when a share or open action cannot be completed.
class FileActionException implements Exception {
  final String message;
  FileActionException(this.message);
  @override
  String toString() => message;
}

/// The `Student Project` folder (app-private).
///
/// WHERE THIS LIVES, AND WHY
///
/// This is the CANONICAL copy the app writes so Share and Open always have a
/// real file to hand to another app, even after a restart. It uses app-specific
/// storage — `getExternalStorageDirectory()` when the device has it, otherwise
/// the app documents directory — which needs no storage permission at all.
///
/// The user-facing "save where you like" location is chosen separately through
/// the Storage Access Framework in [downloadProject] (Android) and that is what
/// makes the ZIP discoverable in the Files app; this folder is the app's own
/// reliable handle on the same bytes.
///
/// The app must NEVER assume a fixed public path (`/storage/emulated/0/...`) is
/// writable: on devices without external storage, or under scoped storage, that
/// fails. Falling back to the documents directory (and never requesting
/// `MANAGE_EXTERNAL_STORAGE`) is what keeps this working on every device.
Future<Directory> studentProjectFolder() async {
  if (kIsWeb) {
    throw FileActionException('Downloads are not available on the web.');
  }

  Directory? base;
  try {
    base = await getExternalStorageDirectory();
  } on Exception {
    base = null;
  }
  base ??= await getApplicationDocumentsDirectory();

  final folder = Directory('${base.path}/$kStudentProjectFolderName');
  if (!await folder.exists()) await folder.create(recursive: true);
  return folder;
}

/// Absolute path a project's archive is (or would be) saved at.
///
/// Exposed so the UI can show the real location rather than a vague label.
Future<String> studentProjectFilePath() async {
  final folder = await studentProjectFolder();
  return '${folder.path}/$kProjectArchiveFileName';
}

/// True when a project archive has already been downloaded.
Future<bool> isProjectDownloaded() async {
  if (kIsWeb) return false;
  try {
    return File(await studentProjectFilePath()).exists();
  } on Exception {
    return false;
  }
}

/// Downloads a purchased project archive and saves it as `index.zip`.
///
/// RETURNS null WHEN THE USER CANCELS the Android save-location picker. That is
/// deliberately distinct from an exception: a dismissal is not an error.
///
/// Server-side purchase verification and authorisation are unchanged — the bytes
/// come from [downloadProjectArchive], whose `project-download` endpoint checks
/// the caller's verified purchase.
///
/// SAVING, IN TWO PARTS
///
///   1. On Android the user is shown the system save-location picker (Storage
///      Access Framework). The chosen destination is written by the platform,
///      so the ZIP is discoverable in the Files app without any broad storage
///      permission. Cancelling here cancels the download.
///   2. A canonical copy is then written into the app's own `Student Project`
///      folder. That copy is what Share and Open use, because the SAF location
///      is not a stable file handle across restarts.
///
/// Re-download is safe and does not accumulate copies: the canonical name is
/// fixed, so it is overwritten in place. The canonical bytes are written to a
/// temporary file first and only renamed into place once the write completed, so
/// an interrupted download can never leave a truncated ZIP that looks
/// successful.
Future<DownloadedProject?> downloadProject({
  required String projectId,
  required String projectTitle,
  void Function(double fraction)? onProgress,
}) async {
  final bytes = await downloadProjectArchive(projectId, onProgress: onProgress);

  // Web: there is no app-writable folder to target. The bytes were authorised
  // server-side by `project-download`; hand them straight to the browser as a
  // normal download and report success. Without this branch the web build threw
  // "Downloads are not available on the web." and the student never got the ZIP.
  if (kIsWeb) {
    browser_download.downloadBytesInBrowser(
      bytes,
      kProjectArchiveFileName,
      kZipMimeType,
    );
    return DownloadedProject(
      path: '',
      projectId: projectId,
      projectTitle: projectTitle,
      sizeBytes: bytes.length,
      downloadedAt: DateTime.now(),
    );
  }

  // Android: let the student choose WHERE the ZIP is saved. `saveFile` writes
  // the bytes itself through SAF and returns null when the picker is dismissed.
  String? savedLocation;
  if (Platform.isAndroid) {
    final Uri? chosen;
    try {
      chosen = await FilePicker.saveFile(
        fileName: kProjectArchiveFileName,
        bytes: bytes,
        mimeType: kZipMimeType,
        dialogTitle: 'Save $kProjectArchiveFileName',
      );
    } on Object catch (error) {
      // The picker itself failed (no SAF activity, OEM quirk). That must not
      // lose the download: fall back to the app-private copy below and keep
      // going rather than surfacing a confusing error.
      debugPrint('Save-location picker failed, using app storage: $error');
      savedLocation = null;
      return _writeCanonicalCopy(
        bytes: bytes,
        projectId: projectId,
        projectTitle: projectTitle,
      );
    }

    if (chosen == null) {
      // Dismissed: report cancellation, write nothing.
      return null;
    }
    savedLocation = chosen.toString();
  }

  final saved = await _writeCanonicalCopy(
    bytes: bytes,
    projectId: projectId,
    projectTitle: projectTitle,
  );
  return DownloadedProject(
    path: saved.path,
    projectId: saved.projectId,
    projectTitle: saved.projectTitle,
    sizeBytes: saved.sizeBytes,
    downloadedAt: saved.downloadedAt,
    savedLocation: savedLocation,
  );
}

/// Writes [bytes] to the canonical app-private `Student Project/index.zip`.
///
/// The `.part` + rename dance means the destination is never seen half-written.
Future<DownloadedProject> _writeCanonicalCopy({
  required Uint8List bytes,
  required String projectId,
  required String projectTitle,
}) async {
  final folder = await studentProjectFolder();
  final finalPath = '${folder.path}/$kProjectArchiveFileName';
  final tempPath = '$finalPath.part';

  try {
    await File(tempPath).writeAsBytes(bytes, flush: true);

    final target = File(finalPath);
    if (await target.exists()) {
      await target.delete();
    }
    await File(tempPath).rename(finalPath);

    return DownloadedProject(
      path: finalPath,
      projectId: projectId,
      projectTitle: projectTitle,
      sizeBytes: bytes.length,
      downloadedAt: DateTime.now(),
    );
  } on FileSystemException catch (error) {
    // Clean up the partial file so the next attempt starts clean.
    try {
      final temp = File(tempPath);
      if (await temp.exists()) await temp.delete();
    } on Exception {
      // Best effort only.
    }
    throw FileActionException(_describeFsError(error));
  }
}

/// True when [path] still points at a readable file on this device.
///
/// Used before showing Share/Open for a previously recorded download: a record
/// can outlive the file (the student cleared app storage), and offering to share
/// a missing file would fail confusingly. Always false on the web.
Future<bool> projectFileExists(String path) async {
  if (kIsWeb || path.isEmpty) return false;
  try {
    return await File(path).exists();
  } on Exception {
    return false;
  }
}

/// Opens the Android share sheet for a downloaded archive.
///
/// Shares the ACTUAL FILE through a FileProvider content URI, never the raw
/// path as text: a path string is meaningless to a receiving app, and sending
/// the path would leak the app's private storage layout without giving the
/// recipient the file.
///
/// The candidate list is decided by Android from the installed apps that declare
/// an `application/zip` handler, so WhatsApp, Gmail and Bluetooth appear only
/// if they are actually installed and capable. No app is hardcoded and no
/// availability is promised.
Future<void> shareDownloadedProject(String path) async {
  if (kIsWeb) {
    throw FileActionException('Sharing is not available on the web.');
  }

  final file = File(path);
  if (!await file.exists()) {
    throw FileActionException('The file is no longer on this device.');
  }

  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: kZipMimeType)],
        fileNameOverrides: [kProjectArchiveFileName],
        subject: 'Student project',
      ),
    );
  } on Exception {
    throw FileActionException('Could not open the share sheet.');
  }
}

/// Opens the downloaded archive with whatever app handles ZIP files.
Future<void> openDownloadedProject(String path) async {
  if (kIsWeb) {
    throw FileActionException(
      'Opening files is not available on the web.',
    );
  }
  final file = File(path);
  if (!await file.exists()) {
    throw FileActionException('The file is no longer on this device.');
  }
  try {
    final result = await OpenFilex.open(path, type: kZipMimeType);
    if (result.type != ResultType.done) {
      throw FileActionException(
        'No app on this device can open a ZIP file.',
      );
    }
  } on FileActionException {
    rethrow;
  } on Exception {
    throw FileActionException('Could not open this file.');
  }
}

/// Human-readable message for the common filesystem failures.
String _describeFsError(FileSystemException error) {
  final code = error.osError?.errorCode;
  // ENOSPC is the one a student can actually act on.
  if (code == 28 || error.message.toLowerCase().contains('space')) {
    return 'Not enough storage space to save the project.';
  }
  if (code == 13 || code == 30) {
    return 'Could not write to the project folder.';
  }
  return 'Could not save the project. Please try again.';
}

/// Formats a byte count for display.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Reads a previously downloaded archive back, for the Purchases screen.
Future<Uint8List?> readDownloadedProject() async {
  if (kIsWeb) return null;
  try {
    final file = File(await studentProjectFilePath());
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } on Exception {
    return null;
  }
}
