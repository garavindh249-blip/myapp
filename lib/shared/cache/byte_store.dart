import 'dart:typed_data';

import 'byte_store_stub.dart'
    if (dart.library.io) 'byte_store_io.dart'
    as impl;

/// A minimal durable byte store keyed by an opaque string.
///
/// The platform implementation is chosen by the conditional import above: a
/// real on-disk store on mobile/desktop (where `dart:io` exists) and a no-op
/// stub on web. Keeping the interface byte-in/byte-out is what lets
/// `PersistentByteCache` stay compilable for web while still persisting on
/// supported platforms, and it gives unit tests an in-memory implementation to
/// inject.
abstract class ByteStore {
  /// Returns the stored bytes for [key], or null when there are none.
  Future<Uint8List?> read(String key);

  /// Persists [bytes] under [key], replacing any previous value.
  Future<void> write(String key, Uint8List bytes);

  /// Removes [key] if present.
  Future<void> delete(String key);
}

/// The on-disk store on platforms that have a filesystem, a no-op elsewhere.
ByteStore createPlatformByteStore({required String folderName}) =>
    impl.createByteStore(folderName: folderName);

/// A store that keeps everything in memory.
///
/// Used by unit tests, and as an explicit fallback on web so callers never have
/// to null-check a missing disk tier.
class InMemoryByteStore implements ByteStore {
  final Map<String, Uint8List> _entries = {};

  /// Number of stored entries, for tests.
  int get length => _entries.length;

  @override
  Future<Uint8List?> read(String key) async => _entries[key];

  @override
  Future<void> write(String key, Uint8List bytes) async {
    _entries[key] = bytes;
  }

  @override
  Future<void> delete(String key) async {
    _entries.remove(key);
  }
}
