import 'dart:async';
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
  int _writeCount = 0;
  bool _evictionScheduled = false;

  Future<Directory?> _dir() async {
    final existing = _folder;
    if (existing != null) return existing;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/$folderName');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _folder = dir;
      // Run eviction once per app start in the background (no sync I/O on UI isolate)
      unawaited(_evictIfNeeded(dir));
      return dir;
    } catch (_) {
      return null;
    }
  }

  File _fileFor(Directory dir, String key) {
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
      // Touch last-access time on read so eviction is closer to LRU
      unawaited(file.setLastModified(DateTime.now()));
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
      final temp = File('${file.path}.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);

      // Do NOT run listSync/statSync after every write. Run async using dir.list() + file.stat() at most once per ~20 writes.
      _writeCount++;
      if (_writeCount >= 20 && !_evictionScheduled) {
        _writeCount = 0;
        _evictionScheduled = true;
        unawaited(_evictIfNeeded(dir).whenComplete(() {
          _evictionScheduled = false;
        }));
      }
    } catch (_) {}
  }

  Future<void> _evictIfNeeded(Directory dir) async {
    try {
      await Future.delayed(Duration.zero);
      final entities = <File>[];
      await for (final entity in dir.list()) {
        if (entity is File) {
          entities.add(entity);
        }
      }
      int totalSize = 0;
      final stats = <File, FileStat>{};
      for (final f in entities) {
        final st = await f.stat();
        totalSize += st.size;
        stats[f] = st;
      }
      const maxBytes = 150 * 1024 * 1024; // 150 MB
      if (totalSize > maxBytes) {
        entities.sort((a, b) => stats[a]!.modified.compareTo(stats[b]!.modified));
        for (final f in entities) {
          if (totalSize <= maxBytes) break;
          final size = stats[f]!.size;
          await f.delete();
          totalSize -= size;
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> delete(String key) async {
    try {
      final dir = await _dir();
      if (dir == null) return;
      final file = _fileFor(dir, key);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
