import 'dart:async';
import 'dart:typed_data';

import 'byte_store.dart';
import 'lru_cache.dart';

/// Two-tier byte cache for downloaded images.
///
/// Tier 1: a small in-memory [LruImageCache] for instant reads.
/// Tier 2: a durable [ByteStore] (real on-disk where a filesystem exists, a
/// no-op on web).
///
/// Concurrent requests for the same [key] share a single in-flight future so a
/// gallery strip and a main preview never download or decode the same file
/// twice. Failed fetches leave no permanently stuck in-flight entry (the future
/// is removed in a `whenComplete`-guarded block) so a retry can proceed.
class PersistentByteCache {
  PersistentByteCache({
    required ByteStore store,
    int maxMemoryItems = 100,
  })  : _store = store,
        _memory = LruImageCache(maxItems: maxMemoryItems);

  final ByteStore _store;
  final LruImageCache _memory;
  final Map<String, Future<Uint8List>> _inFlight = {};

  /// Synchronous memory hit, if any. Allows a widget to paint instantly.
  Uint8List? memory(String key) => _memory.get(key);

  /// Number of in-flight loads. Primarily exposed for tests.
  int get inFlightCount => _inFlight.length;

  /// Returns bytes for [key], loading from disk, or calling [fetch] when
  /// missing. When [key] is already being fetched, the same future is returned.
  Future<Uint8List> resolve(
    String key,
    Future<Uint8List> Function() fetch,
  ) {
    final cached = _memory.get(key);
    if (cached != null) {
      return Future.value(cached);
    }

    final pending = _inFlight[key];
    if (pending != null) {
      return pending;
    }

    final future = _load(key, fetch);
    _inFlight[key] = future;
    return future.whenComplete(() {
      _inFlight.remove(key);
    });
  }

  Future<Uint8List> _load(String key, Future<Uint8List> Function() fetch) async {
    // 1) Disk tier first — best-effort (null on web).
    final onDisk = await _store.read(key);
    if (onDisk != null && onDisk.isNotEmpty) {
      _memory.put(key, onDisk);
      return onDisk;
    }

    // 2) Download.
    final bytes = await fetch();

    // 3) Cache in-memory and persist without blocking the caller.
    if (bytes.isNotEmpty) {
      _memory.put(key, bytes);
      unawaited(_persist(key, bytes));
    }

    return bytes;
  }

  Future<void> _persist(String key, Uint8List bytes) async {
    try {
      await _store.write(key, bytes);
    } catch (_) {
      // Best-effort: a disk write failure should never crash the UI.
    }
  }

  /// Synchronously puts [bytes] into the memory tier and schedules a
  /// best-effort disk write.
  void put(String key, Uint8List bytes) {
    if (bytes.isEmpty) return;
    _memory.put(key, bytes);
    unawaited(_persist(key, bytes));
  }

  /// Clears the memory cache. The disk tier remains intact.
  void clearMemory() {
    _memory.clear();
  }

  /// Removes all cached entries from memory; on-disk contents remain.
  void clear() {
    _memory.clear();
  }
}
