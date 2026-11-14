import 'dart:typed_data';

import 'byte_store.dart';

/// Web (and any platform without `dart:io`): there is no filesystem.
///
/// The persistent tier is a no-op here on purpose. On web the browser already
/// owns an HTTP cache for `telegram-file` responses, and this app keeps bytes
/// in its in-memory LRU; adding a second on-disk tier would mean IndexedDB,
/// which is deliberately out of scope for this change.
ByteStore createByteStore({required String folderName}) => _NoopByteStore();

class _NoopByteStore implements ByteStore {
  @override
  Future<Uint8List?> read(String key) async => null;

  @override
  Future<void> write(String key, Uint8List bytes) async {}

  @override
  Future<void> delete(String key) async {}
}
