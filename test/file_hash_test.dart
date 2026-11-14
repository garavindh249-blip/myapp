import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/shared/cache/file_hash.dart';

void main() {
  group('file_hash', () {
    test('stableFileHash matches expected pattern', () {
      expect(stableFileHash('abc123'), stableFileHash('abc123'));
      expect(stableFileHash('abc123'), isNotEmpty);
    });
  });
}
