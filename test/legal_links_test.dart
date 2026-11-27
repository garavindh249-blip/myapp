import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:myapp/features/auth/auth_controller.dart';
import 'package:myapp/features/auth/login_screen.dart';
import 'package:myapp/features/auth/setup_screen.dart';
import 'package:myapp/features/legal/terms_page.dart';
import 'package:myapp/features/legal/privacy_page.dart';

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('Legal Pages and Links Tests', () {
    testWidgets('TermsPage renders title, draft notice, and sections', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: TermsPage(),
        ),
      );

      expect(find.text('Terms of Use'), findsWidgets);
      expect(find.text('Draft Notice'), findsOneWidget);
      expect(find.text('1. Who these terms are between'), findsOneWidget);
    });

    testWidgets('PrivacyPage renders title, draft notice, and sections', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: PrivacyPage(),
        ),
      );

      expect(find.text('Privacy Policy'), findsWidgets);
      expect(find.text('Draft Notice'), findsOneWidget);
      expect(find.text('1. Who we are'), findsOneWidget);
    });

    testWidgets('LoginScreen displays legal text with links', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(path: '/login', builder: (context, state) => LoginScreen()),
          GoRoute(path: '/terms', builder: (context, state) => const TermsPage()),
          GoRoute(path: '/privacy', builder: (context, state) => const PrivacyPage()),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Terms of Use'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);

      // Tap Terms of Use link
      await tester.tap(find.text('Terms of Use'));
      await tester.pumpAndSettle();
      expect(find.text('1. Who these terms are between'), findsOneWidget);

      // Go back
      await tester.tap(find.byType(IconButton).first);
      await tester.pumpAndSettle();

      expect(find.text('Terms of Use'), findsOneWidget);

      // Tap Privacy Policy link
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();
      expect(find.text('1. Who we are'), findsOneWidget);
    });

    testWidgets('SetupScreen displays legal text with links', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        initialLocation: '/setup',
        routes: [
          GoRoute(path: '/setup', builder: (context, state) => SetupScreen()),
          GoRoute(path: '/terms', builder: (context, state) => const TermsPage()),
          GoRoute(path: '/privacy', builder: (context, state) => const PrivacyPage()),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(
                  AppUser(uid: 'test-uid', email: 'test@example.com', displayName: 'Test User'),
                )),
          ],
          child: MaterialApp.router(
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Terms of Use'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);

      // Tap Privacy Policy link from setup screen
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();
      expect(find.text('1. Who we are'), findsOneWidget);
    });
  });
}
