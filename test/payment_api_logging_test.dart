import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('payment response logging safety', () {
    late String paymentApi;

    setUpAll(() {
      paymentApi = File(
        'lib/features/payments/data/payment_api.dart',
      ).readAsStringSync();
    });

    test('does not log full API response bodies', () {
      expect(paymentApi, isNot(contains('body=\${response.body}')));
      expect(
        paymentApi,
        isNot(contains("debugPrint('[requestAutoReply] Response body")),
      );
      expect(paymentApi, isNot(contains('response.body}')));
    });

    test(
      'does not log raw exceptions or stack traces in payment diagnostics',
      () {
        expect(
          paymentApi,
          isNot(
            contains("debugPrint('[paymentIdToken] getIdToken() failed: \$e')"),
          ),
        );
        expect(
          paymentApi,
          isNot(
            contains("debugPrint('[requestAutoReply] Stack trace: \$stack')"),
          ),
        );
        expect(
          paymentApi,
          isNot(contains('Exception on attempt \${attempt + 1}: \$e')),
        );
      },
    );

    test('payment source has no print() calls', () {
      final paymentsDir = Directory('lib/features/payments');
      final dartFiles = paymentsDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));

      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        final hasPrint = RegExp(r'(?<!debug)\bprint\s*\(').hasMatch(content);
        expect(
          hasPrint,
          isFalse,
          reason: 'Found print() in ${file.path}; use safe debug logging only.',
        );
      }
    });
  });
}
