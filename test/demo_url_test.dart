import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/collection/data/demo_url.dart';

void main() {
  group('parseDemoUrl accepts', () {
    test('a plain https URL', () {
      final result = parseDemoUrl('https://example.com/demo');
      expect(result, isA<DemoUrlOk>());
      expect((result as DemoUrlOk).uri.toString(), 'https://example.com/demo');
      expect(result.schemeWasAdded, isFalse);
    });

    test('http as well as https', () {
      expect(parseDemoUrl('http://example.com'), isA<DemoUrlOk>());
    });

    test('a URL with a path, query and fragment', () {
      final result =
          parseDemoUrl('https://example.com:8443/a/b?x=1&y=2#top') as DemoUrlOk;
      expect(result.uri.host, 'example.com');
      expect(result.uri.path, '/a/b');
      expect(result.uri.queryParameters['y'], '2');
      expect(result.uri.fragment, 'top');
    });

    test('a bare hostname, by adding https', () {
      final result = parseDemoUrl('example.com') as DemoUrlOk;
      expect(result.uri.toString(), 'https://example.com');
      expect(
        result.schemeWasAdded,
        isTrue,
        reason: 'the caller may want to tell the user a scheme was supplied',
      );
    });

    test('a bare hostname with a path', () {
      final result = parseDemoUrl('example.com/app/index.html') as DemoUrlOk;
      expect(result.uri.scheme, 'https');
      expect(result.uri.host, 'example.com');
      expect(result.uri.path, '/app/index.html');
    });

    test('surrounding whitespace, including newlines', () {
      final result = parseDemoUrl('  https://example.com  \n') as DemoUrlOk;
      expect(result.uri.host, 'example.com');
    });

    test('a subdomain and a multi-level public suffix', () {
      expect(
        (parseDemoUrl('https://my-app.vercel.app') as DemoUrlOk).uri.host,
        'my-app.vercel.app',
      );
      expect(
        (parseDemoUrl('https://a.b.github.io/x') as DemoUrlOk).uri.host,
        'a.b.github.io',
      );
    });

    test('an IP address', () {
      expect(parseDemoUrl('https://192.168.1.10:3000'), isA<DemoUrlOk>());
    });
  });

  group('parseDemoUrl refuses', () {
    test('an empty or whitespace-only value', () {
      expect(parseDemoUrl(''), isA<DemoUrlInvalid>());
      expect(parseDemoUrl('    '), isA<DemoUrlInvalid>());
    });

    test('a bare word with no dot', () {
      expect(parseDemoUrl('demo'), isA<DemoUrlInvalid>());
      expect(parseDemoUrl('/local/path'), isA<DemoUrlInvalid>());
    });

    test('a relative path or a sentence', () {
      expect(parseDemoUrl('just some words'), isA<DemoUrlInvalid>());
      expect(parseDemoUrl('some/relative/path'), isA<DemoUrlInvalid>());
    });

    test('a scheme-less value with no dot is not a plausible host', () {
      // A single label cannot be a public website, and guessing an address for
      // it would send the user somewhere they never asked for.
      expect(parseDemoUrl('demo'), isA<DemoUrlInvalid>());
      expect(parseDemoUrl('localhost'), isA<DemoUrlInvalid>());
    });

    test('a dotted scheme-less value is treated as a host, by design', () {
      // `index.html` is syntactically a valid hostname and cannot be told apart
      // from an intranet host without a TLD list. It is normalised, and a host
      // that does not resolve simply fails to load in the browser screen.
      final result = parseDemoUrl('index.html') as DemoUrlOk;
      expect(result.uri.toString(), 'https://index.html');
      expect(result.schemeWasAdded, isTrue);
    });

    test('a URL containing whitespace', () {
      expect(parseDemoUrl('https://exa mple.com'), isA<DemoUrlInvalid>());
    });

    test('dangerous schemes even when a host is present', () {
      for (final url in [
        'javascript:alert(1)//example.com',
        'data:text/html,<h1>x</h1>',
        'file:///etc/passwd',
        'content://com.example/x',
        'blob:https://example.com/abc',
        'intent://scan/#Intent;scheme=zxing;end',
      ]) {
        expect(parseDemoUrl(url), isA<DemoUrlInvalid>(), reason: url);
      }
    });

    test('any scheme that is not http or https', () {
      for (final url in [
        'ftp://example.com/file.zip',
        'mailto:someone@example.com',
        'tel:+911234567890',
        'customscheme://example.com',
      ]) {
        expect(parseDemoUrl(url), isA<DemoUrlInvalid>(), reason: url);
      }
    });

    test('an https URL with no host', () {
      expect(parseDemoUrl('https:///path/only'), isA<DemoUrlInvalid>());
    });
  });

  test('every refusal carries a sentence for the user', () {
    for (final url in ['', 'demo', 'javascript:alert(1)', 'ftp://a.com']) {
      final result = parseDemoUrl(url);
      if (result is DemoUrlInvalid) {
        expect(result.message.trim(), isNotEmpty, reason: url);
        // The message is shown in a SnackBar, so it must not contain a raw URI
        // that the user could mistake for the address that failed.
        expect(result.message, isNot(contains('Exception')));
      }
    }
  });
}
