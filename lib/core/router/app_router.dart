import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/collection/collection_tab.dart';
import '../../../features/collection/models/project.dart';
import '../../../features/collection/providers/collection_providers.dart' show ownerStatusProvider;
import '../../../features/chat/presentation/screens/chat_screen.dart';
import '../../../features/collection/presentation/screens/project_detail_screen.dart';
import '../../../features/collection/presentation/screens/project_upload_screen.dart';
import '../../../features/auth/auth_controller.dart';
import '../../../features/auth/login_screen.dart';
import '../../../features/auth/setup_screen.dart';
import '../../../features/notifications/presentation/notifications_page.dart';
import '../../../features/notifications/services/push_service.dart';
import '../../features/profile/constants/app_info.dart';
import '../../../features/profile/presentation/screens/about_page.dart';
import '../../../features/legal/terms_page.dart';
import '../../../features/legal/privacy_page.dart';
import '../../../features/request/presentation/widgets/my_requests_page.dart';
import '../../../features/profile/presentation/screens/edit_profile_screen.dart';
import '../../../features/profile/presentation/screens/help_support_page.dart';
import '../../../features/profile/presentation/screens/my_purchases_page.dart';
import '../../../features/profile/presentation/screens/saved_projects_page.dart';
import '../../../features/account/presentation/delete_account_screen.dart';
import '../../../features/notifications/presentation/screens/notification_status_screen.dart';
import '../../../features/home/home_shell.dart';
import 'package:google_fonts/google_fonts.dart';

class _AuthRefreshListenable extends ChangeNotifier {
  _AuthRefreshListenable(Ref ref) {
    ref.listen(authStateProvider, (_, _) => notifyListeners());
    ref.listen(userProfileProvider, (_, _) => notifyListeners());
  }
}

final authRefreshListenableProvider = Provider<_AuthRefreshListenable>(
  (ref) => _AuthRefreshListenable(ref),
);

/// Which bottom-navigation tab the shell is showing.
///
/// Lifted out of [HomeShell]'s local state so a notification tap can select
/// the Requests tab from outside the widget tree. -1 means "not selected yet",
/// which tells the shell to leave the user's current tab alone.
final homeTabIndexProvider = StateProvider<int>((ref) => -1);

/// Navigates to wherever a notification tap asked for.
///
/// A tap can arrive before the user has a profile, and the router's redirect
/// will send them to setup instead; that is correct behaviour, not a failure,
/// so nothing here reports an error.
void handleNotificationRoute(
  NotificationRoute route,
  GoRouter router,
  WidgetRef ref,
) {
  switch (route) {
    case ChatRoute(:final chatId):
      router.go('/chat/$chatId');
    case RequestsTabRoute():
      // Explore is the first tab (index 0); the Request tab is index 1.
      ref.read(homeTabIndexProvider.notifier).state = 1;
      router.go('/home');
    case MyRequestsRoute():
      router.go('/my-requests');
    case NotificationsRoute():
      router.go('/notifications');
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ref.watch(authRefreshListenableProvider);
  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      final authAsync = ref.read(authStateProvider);
      if (authAsync.isLoading) return null;
      final user = authAsync.valueOrNull;

      bool isPublicRoute(String path) {
        // Guests may open every browsing surface, including Saved,
        // Notifications, Purchases, Requests and Chats. Auth is enforced on
        // the protected WRITE (save / purchase / send / submit), never on
        // merely opening a screen.
        if (path == '/' ||
            path == '/home' ||
            path == '/explore' ||
            path == '/about' ||
            path == '/help-support' ||
            path == '/login' ||
            path == '/terms' ||
            path == '/privacy' ||
            path == '/saved-projects' ||
            path == '/notifications' ||
            path == '/my-purchases' ||
            path == '/my-requests') {
          return true;
        }
        if (path.startsWith('/project/') || path.startsWith('/chat/')) {
          return true;
        }
        return false;
      }

      if (user == null) {
        if (isPublicRoute(loc)) {
          if (loc == '/') return '/home';
          return null;
        }
        final safeFrom = (loc.startsWith('/') && !loc.startsWith('//') && loc != '/login' && loc != '/setup')
            ? loc
            : '/home';
        return '/login?from=${Uri.encodeComponent(safeFrom)}';
      }

      final profileAsync = ref.read(userProfileProvider);
      if (profileAsync.isLoading) return null;
      final hasProfile = profileAsync.valueOrNull != null;
      if (!hasProfile) {
        return loc == '/setup' ? null : '/setup';
      }
      if (loc.startsWith('/upload')) {
        final isOwner = ref.read(ownerStatusProvider);
        if (!isOwner) {
          return '/home';
        }
      }
      if (loc == '/' || loc == '/login' || loc == '/setup') return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (context, state) => const _SplashScreen()),
      GoRoute(path: '/login', builder: (context, state) => LoginScreen()),
      GoRoute(path: '/setup', builder: (context, state) => SetupScreen()),
      GoRoute(path: '/home', builder: (context, state) => HomeShell()),
      GoRoute(
        path: '/collection',
        builder: (context, state) => CollectionTab(),
      ),
      GoRoute(
        path: '/project/:projectId',
        builder: (context, state) {
          final projectId = state.pathParameters['projectId'] ?? '';
          final initial = state.extra is Project
              ? state.extra as Project
              : null;
          return ProjectDetailScreen(
            projectId: projectId,
            initialProject: initial,
          );
        },
      ),
      GoRoute(
        path: '/upload',
        builder: (context, state) {
          // The project being edited travels as `extra`; a bare /upload
          // (no extra) creates a new project.
          final editing = state.extra is Project
              ? state.extra! as Project
              : null;
          return ProjectUploadScreen(editingProject: editing);
        },
      ),
      // One chat per student; chatId is always the student's uid.
      GoRoute(
        path: '/chat/:chatId',
        builder: (context, state) {
          final chatId = state.pathParameters['chatId'] ?? '';

          // `extra` is how `openProjectChat` hands over the composer draft. It
          // is typed, so only an actual ProjectChatDraft is accepted, and it is
          // absent on every other entry point (Messages tab, notification tap,
          // request success screen) — those simply get a blank composer.
          //
          // go_router does not re-deliver `extra` on browser back/forward or
          // route restoration, so a restored chat opens empty rather than
          // re-seeding (and potentially re-sending) a draft.
          final draft = state.extra is ProjectChatDraft
              ? state.extra as ProjectChatDraft
              : null;

          return ChatScreen(
            chatId: chatId,
            draftText: draft?.text,
            // Carries the project so the FIRST message the student sends is a
            // project message, which is what triggers the backend's automatic
            // "Pay to Claim" reply.
            draftProject: draft?.project,
            // Buy intent: bring the (single) payment card into view.
            focusProjectCard: draft?.focusProjectCard ?? false,
          );
        },
      ),
      // Profile sub pages. Each is a full pushed route, so the bottom
      // navigation bar stays visible on the root Profile tab only.
      GoRoute(
        path: '/edit-profile',
        builder: (context, state) => EditProfileScreen(),
      ),
      GoRoute(
        path: '/saved-projects',
        builder: (context, state) => SavedProjectsPage(),
      ),
      GoRoute(
        path: '/my-requests',
        builder: (context, state) => MyRequestsPage(),
      ),
      // The owner's Requests inbox, as its own address.
      //
      // Opens the shell; Collection is the default first tab. Notification taps
      // that target requests select the Request tab via [homeTabIndexProvider].
      GoRoute(
        path: '/requests',
        builder: (context, state) => HomeShell(initialTabIndex: 1),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => NotificationsPage(),
      ),
      GoRoute(
        path: '/my-purchases',
        builder: (context, state) => MyPurchasesPage(),
      ),
      GoRoute(
        path: '/help-support',
        builder: (context, state) => HelpSupportPage(),
      ),
      GoRoute(path: '/about', builder: (context, state) => AboutPage()),
      GoRoute(path: '/terms', builder: (context, state) => const TermsPage()),
      GoRoute(path: '/privacy', builder: (context, state) => const PrivacyPage()),
      // Google Play requires an in-app path to delete an account. Present on
      // every platform, including the web build.
      GoRoute(
        path: '/delete-account',
        builder: (context, state) => DeleteAccountScreen(),
      ),
      // TESTING AID — hide before the Play Store release.
      GoRoute(
        path: '/notification-status',
        builder: (context, state) => NotificationStatusScreen(),
      ),
    ],
  );
});

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFF0A0F1D),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Campus Background Image with graceful fallback
          Image.asset(
            'assets/images/campus_bg.jpg',
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                Container(color: Color(0xFF0F172A)),
          ),

          // 2. Coordinated Deep Slate Navy Vignette Overlay
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF0A0F1D).withValues(alpha: 0.65),
                    Color(0xFF0A0F1D).withValues(alpha: 0.85),
                    Color(0xFF050811).withValues(alpha: 0.96),
                  ],
                  stops: [0.0, 0.50, 1.0],
                ),
              ),
            ),
          ),

          // 3. Central Brand Identity & Subtle Loading Indicator
          Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF102028),
                      border: Border.all(
                        color: Color(0xFFE5B842).withValues(alpha: 0.60),
                        width: 2.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0xFFE5B842).withValues(alpha: 0.28),
                          blurRadius: 32,
                          offset: Offset(0, 6),
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 20,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    padding: EdgeInsets.all(14),
                    child: ClipOval(
                      child: Image.asset(
                        'assets/app.png',
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          Icons.school,
                          color: Color(0xFFE5B842),
                          size: 52,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 28),
                  Text(
                    AppInfo.appName,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -0.5,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Campus Community Marketplace',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      color: Color(0xFF94A3B8),
                      letterSpacing: 0.3,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  SizedBox(height: 36),
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Color(0xFFE5B842),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
