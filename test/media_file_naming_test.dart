import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

import 'package:myapp/features/chat/data/media_source.dart';

void main() {
  group('downloadedFileName', () {
    test('is deterministic, so the same attachment maps to the same file', () {
      final a = downloadedFileName('abc123', 'index-1.zip');
      final b = downloadedFileName('abc123', 'index-1.zip');
      expect(a, b);
    });

    test('differs per file id, so two files never share a name', () {
      expect(
        downloadedFileName('abc123', 'project.zip'),
        isNot(downloadedFileName('def456', 'project.zip')),
      );
    });

    test('keeps the readable stem and the real extension', () {
      final name = downloadedFileName('abc123', 'index-1.zip');
      expect(name, startsWith('index-1_'));
      expect(name, endsWith('.zip'));
    });

    test('handles a name with no extension', () {
      expect(downloadedFileName('abc123', 'README'), startsWith('README_'));
    });

    test('strips any path so a hostile name cannot escape the folder', () {
      // A traversal attempt must not produce `..` segments in the result.
      final name = downloadedFileName('abc123', '../../etc/passwd');
      expect(name, isNot(contains('/')));
      expect(name, isNot(contains('..')));
      expect(name, startsWith('passwd_'));
    });

    test('strips characters the platform would refuse', () {
      final name = downloadedFileName('abc', r'a<b>c:d*e?.zip');
      expect(RegExp(r'[^A-Za-z0-9._ -]').hasMatch(name), isFalse);
    });

    test('never returns an empty name', () {
      expect(downloadedFileName('abc', ''), isNotEmpty);
      expect(downloadedFileName('abc', '///'), isNotEmpty);
    });
  });

  group('sanitiseFileName', () {
    test('keeps ordinary names intact', () {
      expect(sanitiseFileName('index-1.zip'), 'index-1.zip');
      expect(
        sanitiseFileName('My Report (final).pdf'),
        'My Report _final_.pdf',
      );
    });

    test('keeps letters, digits, dots, dashes and spaces', () {
      expect(
        sanitiseFileName('My Report-final v2.pdf'),
        'My Report-final v2.pdf',
      );
    });

    test('removes directories from either separator', () {
      expect(sanitiseFileName('a/b/c.txt'), 'c.txt');
      expect(sanitiseFileName(r'a\b\c.txt'), 'c.txt');
    });

    test('falls back to a usable name', () {
      expect(sanitiseFileName(''), 'file');
      expect(sanitiseFileName('   '), 'file');
    });
  });

  group('chat_media folder', () {
    test('is named chat_media, as the download flow documents', () {
      // Downloads stay in the app-private folder; the constant is what keeps
      // the downloader and the finder pointing at the same place.
      expect(kChatMediaFolderName, 'chat_media');
    });
  });

  group('share_plus wiring', () {
    test('the platform interface is available so Share can be compiled', () {
      // Guards against the dependency being removed while `shareSavedFile`
      // still references it: the analyzer would pass but the build would not.
      expect(SharePlus.instance, isNotNull);
    });
  });
}
