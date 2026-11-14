import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'background_handler.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'features/auth/auth_controller.dart';
import 'features/notifications/presentation/widgets/push_permission_banner.dart'
    show pushRegistrationServiceProvider;
// Only the push helpers are imported; the background handler itself stays in
// its own library, and importing both would make its name ambiguous.
import 'features/notifications/services/push_service.dart'
    show NotificationRoute, PushService, takePendingWebTap;
import 'features/profile/constants/app_info.dart';
import 'firebase_options.dart';

/// Scroll behavior that ALSO lets a mouse drag scrollables.
///
/// Flutter's default [MaterialScrollBehavior.dragDevices] deliberately
/// excludes [PointerDeviceKind.mouse] (a Flutter 2.5 breaking change), so on
/// Chrome a horizontal `PageView` — such as the project image gallery — cannot
/// be swiped with a mouse at all: it only responds to touch. Adding the mouse
/// here restores drag/pan for the gallery and the full-screen viewer on the
/// web while leaving every other platform and touch gesture unchanged.
class AppScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Must be registered before the app starts, and only where it exists: the
  // web implementation throws UnsupportedError because background delivery on
  // web is handled by web/firebase-messaging-sw.js instead.
  //
  // This top-level handler is what makes a notification arrive when the app is
  // CLOSED on Android: the system spins up the engine and calls it. It must
  // stay a top-level function and must stay registered here, before runApp.
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  runApp(ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerStatefulWidget {
  MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  /// Token registration is fired from build(), but build() runs many times, so
  /// this latch keeps it to a single call per app session.
  bool _pushRegistered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // After the first frame, so the router and the navigator both exist by the
    // time a cold-start notification tap tries to navigate.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startPush();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;

    // CHANGED (Step 10): the old permission controller and its refresh-on-
    // resume hook are gone. What replaces it is a silent re-register, which is
    // idempotent and cheap, so it is safe to do on every return to the app:
    // if the user enabled notifications in the phone's settings while the app
    // was backgrounded, the token is now picked up immediately.
    _registerPushToken();

    // On the web, a tap on an already-open tab is what brought the tab back to
    // the foreground, so this is the moment to act on it.
    _drainWebTap();
  }

  void _startPush() {
    // Captured once: the router instance is stable for the life of the app,
    // and reading it inside the callback would be a provider read from a
    // non-widget context.
    final router = ref.read(appRouterProvider);

    // CHANGED (Step 10): constructed directly instead of through the old
    // pushServiceProvider, which lived in the deleted
    // notification_providers.dart. PushService holds no state, so a provider
    // bought nothing.
    PushService().start(
      // Deferred, not immediate: see [_navigateWhenReady].
      onRoute: (route) => _navigateWhenReady(route, router),
    );

    // Keeps the stored token in step with FCM's own rotation.
    ref.read(pushRegistrationServiceProvider).startRefreshListener();

    // A web tap that launched this tab, or one the service worker parked in
    // localStorage while the tab was in the background.
    _drainWebTap();
  }

  /// Registers this device's push token, silently, once per session.
  ///
  /// Never prompts: the permission belongs to Home's first arrival. Safe to
  /// call repeatedly, because the server upserts the same row.
  void _registerPushToken() {
    if (_pushRegistered) return;
    _pushRegistered = true;

    // Deferred so this never awaits a network round trip inside build().
    Future<void>.microtask(() async {
      try {
        await ref.read(pushRegistrationServiceProvider).registerSilently();
      } catch (_) {
        // Silent by design: push is a courtesy and must never block startup.
      }
    });
  }

  void _drainWebTap() {
    if (!kIsWeb || !mounted) return;
    final router = ref.read(appRouterProvider);

    () async {
      final route = await takePendingWebTap();
      if (route == null || !mounted) return;
      await _navigateWhenReady(route, router);
    }();
  }

  /// Navigates, but only once the router will not throw the destination away.
  ///
  /// A notification tap can arrive at COLD START, before Firebase Auth has
  /// restored the session. `go('/chat/x')` at that moment is redirected to
  /// /login and then to /home, and the destination is lost for good — which is
  /// exactly the "tap and land somewhere that already knows nothing new"
  /// symptom. Waiting for the auth state to settle is what makes the tap land.
  Future<void> _navigateWhenReady(
    NotificationRoute route,
    GoRouter router,
  ) async {
    for (var i = 0; i < 40; i++) {
      final auth = ref.read(authStateProvider);
      if (!auth.isLoading && auth.valueOrNull != null) break;
      await Future<void>.delayed(Duration(milliseconds: 150));
    }
    if (!mounted) return;
    handleNotificationRoute(route, router, ref);
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);

    // CHANGED (Step 10): the token is re-registered silently on every launch
    // while signed in, so a reinstall, a restore or a cleared table heals
    // itself without the user doing anything. Nothing is prompted here; the
    // permission dialog belongs to Home's first arrival.
    _registerPushToken();

    return MaterialApp.router(
      title: AppInfo.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
      // Lets a mouse drag the image gallery / viewer on Chrome web.
      scrollBehavior: AppScrollBehavior(),
    );
  }
}
