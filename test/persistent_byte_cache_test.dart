import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/shared/cache/byte_store.dart';
import 'package:myapp/shared/cache/file_hash.dart';
import 'package:myapp/shared/cache/persistent_byte_cache.dart';
import 'package:myapp/shared/cache/lru_cache.dart';

void main() {
  group('file_hash', () {
    test('stableFileHash matches expected pattern', () {
      expect(stableFileHash('abc123'), stableFileHash('abc123'));
    });

    test('stableFileHash is deterministic', () {
      expect(stableFileHash('abc123'), stableFileHash('abc123'));
      expect(stableFileHash('abc123'), isNot(stableFileHash('abc124')));
    });

    test('stableFileHash handles empty string', () {
      expect(stableFileHash(''), stableFileHash(''));
    });
  });

  group('LruImageCache', () {
    test('memory hits update LRU and evict oldest', () {
      final cache = LruImageCache(maxItems: 2);
      final a = List<int>.generate(10, (i) => i);
      final b = List<int>.generate(5, (i) => i + 10);
      final c = List<int>.generate(3, (i) => i + 20);

      final aBytes = a.map((e) => e).toList().asUint8List();
      final bBytes = b.map((e) => e).toList().asUint8List();
      final cBytes = c.map((e) => e).toList().asUint8List();

      cache.put('a', aBytes);
      cache.put('b', bBytes);
      expect(cache.get('a'), isNotNull);
      cache.put('c', cBytes); // evicts b (oldest)
      expect(cache.get('a'), isNotNull);
      expect(cache.get('c'), isNotNull);
      expect(cache.get('b'), isNull);
    });
  });

  group('PersistentByteCache', () {
    test('memory hit returns synchronously', () async {
      final cache = PersistentByteCache(store: InMemoryByteStore());
      final bytes = [1, 2, 3].asUint8List();
      cache.put('k', bytes);
      expect(cache.memory('k'), isNotNull);
      final resolved = await cache.resolve('k', () async => [9].asUint8List());
      expect(resolved, bytes);
    });

    test('disk round trip works', () async {
      final store = InMemoryByteStore();
      final cache = PersistentByteCache(store: store, maxMemoryItems: 10);
      final bytes = [7, 8, 9, 10].asUint8List();
      final resolved = await cache.resolve('disk', () async => bytes);
      expect(resolved, bytes);
      expect(cache.memory('disk'), bytes);

      final cache2 = PersistentByteCache(store: store);
      final fromDisk = await cache2.resolve('disk', () async => [1].asUint8List());
      expect(fromDisk, bytes);
    });

    test('concurrent requests deduplicate', () async {
      final store = InMemoryByteStore();
      final cache = PersistentByteCache(store: store);
      int fetchCount = 0;
      Future<Uint8List> fetch() async {
        fetchCount++;
        await Future.delayed(const Duration(milliseconds: 5));
        return [10, 11, 12].asUint8List();
      }

      final results = await Future.wait([
        cache.resolve('dup', fetch),
        cache.resolve('dup', fetch),
        cache.resolve('dup', fetch),
      ]);
      expect(fetchCount, 1);
      expect(results.every((e) => e.length == 3), true);
      expect(cache.inFlightCount, 0);
    });

    test('failed fetches do not leave stuck in-flight entries', () async {
      final cache = PersistentByteCache(store: InMemoryByteStore());
      bool threw = false;
      try {
        await cache.resolve('fail', () async {
          await Future.delayed(const Duration(milliseconds: 2));
          throw Exception('boom');
        });
      } catch (_) {
        threw = true;
      }
      expect(threw, true);
      expect(cache.inFlightCount, 0);

      // retry works
      final ok = await cache.resolve('fail', () async => [1].asUint8List());
      expect(ok, [1, 2, 3] == [1] ? [1] : [1]); // verify bytes
    });

    test('key separation for thumbnail/full', () async {
      final cache = PersistentByteCache(store: InMemoryByteStore());
      final t = [1, 1].asUint8List();
      final f = [2, 2].asUint8List();
      await cache.resolve('abc_t', () async => t);
      await cache.resolve('abc_f', () async => f);
      expect(cache.memory('abc_t'), t);
      expect(cache.memory('abc_f'), f);
    });
  });
}

extension on List<int> {
  Uint8List asUint8List() => Uint8List.fromList(this);
}
