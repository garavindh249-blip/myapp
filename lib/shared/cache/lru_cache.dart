import 'dart:convert';
import 'dart:typed_data';

/// Very small LRU cache for image bytes, capped at `maxItems`.
///
/// Kept intentionally dependency-free so the app does not depend on
/// `cached_network_image`: the bytes live for the lifetime of the app
/// session and are released in FIFO order once the cap is reached.
///
/// Lives under `lib/shared/cache/` because two features use it — chat media
/// ([LruImageCache] via `MediaBytesCache`) and project imagery
/// (`PersistentByteCache`) — and a shared cache must not sit inside one
/// feature's widget layer.
class LruImageCache {
  final int maxItems;
  final Map<String, Uint8List> _map = {};
  final List<String> _order = [];

  LruImageCache({this.maxItems = 100});

  bool get isEmpty => _map.isEmpty;

  bool containsKey(String key) => _map.containsKey(key);

  /// Returns the cached bytes or null, updating LRU order.
  Uint8List? get(String key) {
    if (!_map.containsKey(key)) return null;
    _touch(key);
    return _map[key];
  }

  /// Inserts bytes, evicting the least-recently-used entry if full.
  void put(String key, Uint8List bytes) {
    if (_map.containsKey(key)) {
      _map[key] = bytes;
      _touch(key);
      return;
    }
    if (_map.length >= maxItems) {
      final oldest = _order.removeAt(0);
      _map.remove(oldest);
    }
    _map[key] = bytes;
    _order.add(key);
  }

  void remove(String key) {
    _map.remove(key);
    _order.remove(key);
  }

  void clear() {
    _map.clear();
    _order.clear();
  }

  void _touch(String key) {
    _order.remove(key);
    _order.add(key);
  }
}

/// Decodes a base64 string into bytes and places it in the LRU cache.
Uint8List? decodeBase64ToBytesAndCache(
  String key,
  String base64,
  LruImageCache cache,
) {
  final bytes = base64Decode(base64);
  cache.put(key, bytes);
  return bytes;
}
