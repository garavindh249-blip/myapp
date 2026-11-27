import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/auth/auth_guard.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/app_button.dart';
import '../profile/constants/app_info.dart';
import 'auth_controller.dart';

class LoginScreen extends ConsumerStatefulWidget {
  LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _loading = false;

  void _navigateToReturnRoute() {
    final uid = ref.read(authStateProvider).valueOrNull?.uid ??
        FirebaseAuth.instance.currentUser?.uid;
    final pending = ref.read(pendingActionProvider);

    // A message typed as a guest is sent from their real chat. The pending
    // action is deliberately NOT cleared here: ChatScreen consumes it right
    // before sending, which is what makes it happen exactly once (including
    // the case where the router first detours through profile setup).
    if (pending != null &&
        pending.type == ProtectedActionType.sendMessage &&
        uid != null) {
      // Land back in the shell on Messages. The chat screen there consumes the
      // pending text and sends it once, after the profile/identity is ready.
      ref.read(homeTabIndexProvider.notifier).state = 2;
      context.go('/home');
      return;
    }

    // The guest was filling the Request form (tab 1). Reopen that tab; the form
    // restores the pending payload and submits once after revalidation.
    if (pending != null && pending.type == ProtectedActionType.submitRequest) {
      ref.read(homeTabIndexProvider.notifier).state = 1;
      context.go('/home');
      return;
    }

    final from = GoRouterState.of(context).uri.queryParameters['from'];
    if (isValidInternalRoute(from)) {
      context.go(from!);
    } else {
      context.go('/home');
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await ref.read(authControllerProvider).signInWithGoogle();
      if (mounted) _navigateToReturnRoute();
    } on AuthException catch (e) {
      if (mounted) _showError(e.message);
    } catch (_) {
      if (mounted) _showError('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// DEVELOPMENT ONLY — see [kTestLoginEnabled].
  Future<void> _testLogin() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await ref.read(authControllerProvider).signInWithTestEmailAndPassword();
      if (mounted) _navigateToReturnRoute();
    } on AuthException catch (e) {
      if (mounted) _showError(e.message);
    } catch (_) {
      if (mounted) _showError('Could not sign in to the test account.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// DEVELOPMENT ONLY — see [kSkipLoginEnabled].
  Future<void> _skipLogin() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await ref.read(authControllerProvider).signInWithTestAccount();
      if (mounted) _navigateToReturnRoute();
    } on AuthException catch (e) {
      if (mounted) _showError(e.message);
    } catch (_) {
      if (mounted) _showError('Could not create a test account.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFF0A0F1D),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. High-resolution Cinematic Campus Background
          Image.asset(
            'assets/images/campus_bg.jpg',
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Container(
              color: Color(0xFF0F172A),
            ),
          ),

          // 2. Translucent Gradient Overlay for optimal legibility & depth
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF0A0F1D).withValues(alpha: 0.35),
                    Color(0xFF0A0F1D).withValues(alpha: 0.60),
                    Color(0xFF080D1A).withValues(alpha: 0.90),
                    Color(0xFF050811).withValues(alpha: 0.98),
                  ],
                  stops: [0.0, 0.35, 0.70, 1.0],
                ),
              ),
            ),
          ),

          // 3. Responsive Login Interface
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 420),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 36,
                    ),
                    decoration: BoxDecoration(
                      color: Color(0xFF101C2B).withValues(alpha: 0.82),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 36,
                          offset: Offset(0, 18),
                        ),
                        BoxShadow(
                          color: AppTheme.primary.withValues(alpha: 0.18),
                          blurRadius: 48,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // App Brand Emblem
                        Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF102028),
                            border: Border.all(
                              color: AppTheme.brandGold
                                  .withValues(alpha: 0.55),
                              width: 2.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.brandGold
                                    .withValues(alpha: 0.28),
                                blurRadius: 28,
                                offset: Offset(0, 6),
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.4),
                                blurRadius: 16,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          padding: EdgeInsets.all(14),
                          child: ClipOval(
                            child: Image.asset(
                              'assets/app.png',
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) =>
                                  Icon(
                                Icons.school,
                                color: AppTheme.brandGold,
                                size: 48,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 28),

                        // Title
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
                        SizedBox(height: 10),

                        // Subtitle
                        Text(
                          'Buy and sell projects with your campus community.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            height: 1.45,
                            color: Color(0xFFCBD5E1),
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        SizedBox(height: 36),

                        // Google Sign-In Button
                        AppButton(
                          onPressed: _signInWithGoogle,
                          loading: _loading,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'G',
                                  style: TextStyle(
                                    color: Color(0xFF4285F4),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    fontFamily: 'sans-serif',
                                  ),
                                ),
                              ),
                              SizedBox(width: 14),
                              Flexible(
                                child: Text(
                                  'Continue with Google',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.2,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Test Login for Dev — real Firebase email/password
                        // sign-in, debug builds only.
                        if (kTestLoginEnabled) ...[
                          SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: OutlinedButton(
                              onPressed: _loading ? null : _testLogin,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.brandGold,
                                disabledForegroundColor: AppTheme.brandGold
                                    .withValues(alpha: 0.5),
                                side: BorderSide(
                                  color: AppTheme.brandGold
                                      .withValues(alpha: 0.55),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                textStyle: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.2,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.bolt_rounded, size: 20),
                                  SizedBox(width: 8),
                                  Flexible(child: Text('Test Login', overflow: TextOverflow.ellipsis)),
                                  SizedBox(width: 10),
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.brandGold
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'DEBUG',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.6,
                                        color: AppTheme.brandGold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],

                        // Skip Login for Dev
                        if (kSkipLoginEnabled) ...[
                          SizedBox(height: 20),
                          Divider(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.15),
                          ),
                          SizedBox(height: 10),
                          TextButton(
                            onPressed: _loading ? null : _skipLogin,
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.brandGold,
                            ),
                            child: Text(
                              'Skip login (DEV ONLY - not in release)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        SizedBox(height: 16),
                        TextButton(
                          onPressed: _loading ? null : () {
                            ref.read(pendingActionProvider.notifier).state = null;
                            context.go('/home');
                          },
                          child: Text(
                            'Explore as Guest',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.brandGold,
                            ),
                          ),
                        ),
                        SizedBox(height: 20),

                        // Terms and Privacy
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'By continuing you agree to our ',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Colors.white.withValues(alpha: 0.55),
                              ),
                            ),
                            InkWell(
                              onTap: () => context.push('/terms'),
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                                child: Text(
                                  'Terms of Use',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: AppTheme.brandGold,
                                    decoration: TextDecoration.underline,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              ' and ',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Colors.white.withValues(alpha: 0.55),
                              ),
                            ),
                            InkWell(
                              onTap: () => context.push('/privacy'),
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                                child: Text(
                                  'Privacy Policy',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: AppTheme.brandGold,
                                    decoration: TextDecoration.underline,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              '.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Colors.white.withValues(alpha: 0.55),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
