import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'byte_store.dart';
import 'file_hash.dart';

/// A filesystem-backed [ByteStore], chosen automatically on platforms that
/// have `dart:io` (Android, iOS, desktop).
///
/// This file is only ever compiled for those platforms: the conditional import
/// in `byte_store.dart` swaps in `byte_store_stub.dart` on web, so `dart:io`
/// and `path_provider` never reach a web build.
ByteStore createByteStore({required String folderName}) =>
    _FileByteStore(folderName);

class _FileByteStore implements ByteStore {
  _FileByteStore(this.folderName);

  final String folderName;

  /// Resolved once and reused; null until the first successful lookup.
  Directory? _folder;

  Future<Directory?> _dir() async {
    final existing = _folder;
    if (existing != null) return existing;
    try {
      final base = await getTemporaryDirectory();
      final dir = Directory('${base.path}/$folderName');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _folder = dir;
      return dir;
    } catch (_) {
      // An unavailable temp directory simply means "no disk tier": callers
      // fall back to memory and the network rather than crashing.
      return null;
    }
  }

  File _fileFor(Directory dir, String key) {
    // A stable FNV hash keeps the name short and collision-resistant, and the
    // sanitised suffix keeps the file recognisable when debugging. Keys are
    // Telegram file ids plus a `_t`/`_f` variant, so this never escapes the
    // folder.
    final safe = key.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final suffix = safe.length > 120 ? safe.substring(0, 120) : safe;
    return File('${dir.path}/${stableFileHash(key)}_$suffix.img');
  }

  @override
  Future<Uint8List?> read(String key) async {
    try {
      final dir = await _dir();
      if (dir == null) return null;
      final file = _fileFor(dir, key);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    try {
      final dir = await _dir();
      if (dir == null) return;
      final file = _fileFor(dir, key);
      // Write to a temporary sibling first, then rename, so a crash mid-write
      // can never leave a half-written image in the readable path.
      final temp = File('${file.path}.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } catch (_) {
      // Persisting is best-effort; a failure must never surface to the UI.
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      final dir = await _dir();
      if (dir == null) return;
      final file = _fileFor(dir, key);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Ignore: deleting a missing cache file is not an error.
    }
  }
}
