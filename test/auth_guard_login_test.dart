// Tests that the shared auth guard keeps PROTECTED actions behind login
// WITHOUT blocking page access.
//
// `executeWithAuth` is the one wrapper used by Save / Message / Purchase /
// Send / Submit. These pin the contract:
//   * a guest sees a contextual prompt and stays put; nothing is queued until
//     they actually choose to log in;
//   * "Maybe later" changes nothing and runs nothing;
//   * choosing "Log in" queues the action and opens `/login`;
//   * a signed-in user runs the action immediately, is NOT redirected, and
//     queues nothing.
//
// No Firebase or network is touched: the auth-state stream and the router are
// both overridden.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:myapp/core/auth/auth_guard.dart';
import 'package:myapp/features/auth/auth_controller.dart'
    show AppUser, authStateProvider;

class _Action extends ConsumerWidget {
  const _Action({required this.onAuthenticated});

  final VoidCallback onAuthenticated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ElevatedButton(
      onPressed: () => executeWithAuth(
        ref: ref,
        context: context,
        type: ProtectedActionType.saveProject,
        entityId: 'p1',
        onAuthenticated: onAuthenticated,
      ),
      child: const Text('Save'),
    );
  }
}

GoRouter _router(Widget home) => GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/home', builder: (c, s) => Scaffold(body: home)),
        GoRoute(
          path: '/login',
          builder: (c, s) =>
              const Scaffold(body: Center(child: Text('LOGIN'))),
        ),
      ],
    );

ProviderContainer _guestContainer() => ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream<AppUser?>.value(null)),
      ],
    );

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: _router(
          _Action(onAuthenticated: () {}),
        ),
      ),
    ),
  );
  await tester.pump();
  // Force the auth stream into its data state so the guard's synchronous
  // `ref.read(authStateProvider)` sees the guest (null) user.
  await container.read(authStateProvider.future);
}

void main() {
  testWidgets('guest: the prompt explains the action and nothing is queued yet',
      (tester) async {
    final container = _guestContainer();
    addTearDown(container.dispose);
    await _pump(tester, container);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Save this project?'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Maybe later'), findsOneWidget);
    expect(
      container.read(pendingActionProvider),
      isNull,
      reason: 'nothing is queued until the guest actually chooses to log in',
    );
    expect(find.text('LOGIN'), findsNothing);
  });

  testWidgets('guest: "Maybe later" runs nothing and queues nothing',
      (tester) async {
    var onAuthCalled = false;
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream<AppUser?>.value(null)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: _router(
            _Action(onAuthenticated: () => onAuthCalled = true),
          ),
        ),
      ),
    );
    await tester.pump();
    await container.read(authStateProvider.future);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybe later'));
    await tester.pumpAndSettle();

    expect(onAuthCalled, isFalse);
    expect(container.read(pendingActionProvider), isNull);
    expect(find.text('LOGIN'), findsNothing,
        reason: 'the guest stays on the page they were on');
  });

  testWidgets('guest: choosing Log in queues the action and opens /login',
      (tester) async {
    final container = _guestContainer();
    addTearDown(container.dispose);
    await _pump(tester, container);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();

    final pending = container.read(pendingActionProvider);
    expect(pending, isA<PendingAction>());
    expect(pending!.type, ProtectedActionType.saveProject);
    expect(pending.entityId, 'p1');
    expect(find.text('LOGIN'), findsOneWidget,
        reason: 'a guest who chose to authenticate is sent to /login');
  });

  testWidgets('signed-in: protected action runs immediately, no redirect',
      (tester) async {
    var onAuthCalled = false;
    final container = ProviderContainer(
      overrides: [
        authStateProvider
            .overrideWith((ref) => Stream<AppUser?>.value(AppUser(uid: 'u1'))),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: _router(
            _Action(onAuthenticated: () => onAuthCalled = true),
          ),
        ),
      ),
    );
    await tester.pump();
    // Force the auth stream into its data state so the guard sees the
    // signed-in user and runs the action immediately.
    await container.read(authStateProvider.future);
    expect(onAuthCalled, isFalse);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(onAuthCalled, isTrue, reason: 'a signed-in user runs the action');
    expect(container.read(pendingActionProvider), isNull,
        reason: 'no pending action is queued for a signed-in user');
    expect(find.text('LOGIN'), findsNothing,
        reason: 'a signed-in user is not redirected to login');
  });
}
