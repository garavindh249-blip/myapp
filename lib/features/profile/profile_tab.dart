import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../auth/auth_controller.dart';
import '../../services/rating_service.dart';
// `authStateProvider` exists in both auth_controller (AppUser) and
// collection_providers (FirebaseAuth User). Profile wants the AppUser one for
// the header photo, so the collection one is hidden here.
import '../collection/providers/collection_providers.dart'
    hide authStateProvider;
import '../notifications/presentation/widgets/notifications_settings_tile.dart';
import 'constants/app_info.dart';
import 'presentation/widgets/profile_header_card.dart';
import 'presentation/widgets/profile_state_views.dart';
import 'presentation/widgets/theme_settings_tile.dart';

/// The Profile tab: who you are, then the way into everything else.
class ProfileTab extends ConsumerStatefulWidget {
  const ProfileTab({super.key});

  @override
  ConsumerState<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends ConsumerState<ProfileTab> {
  bool _isLoggingOut = false;

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    if (_isLoggingOut) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Log out?'),
        content: Text(
          'You will need to sign in again to see your projects and messages.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text('Log out'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isLoggingOut = true);

    try {
      // Only signs out of Firebase and Google. The users/{uid} document is
      // left in place on purpose.
      await ref.read(authControllerProvider).signOut();
      // The router's auth listener redirects to /login on its own.
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _isLoggingOut = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoggingOut = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Could not log out. Please try again.')),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final authAsync = ref.watch(authStateProvider);
    final user = authAsync.valueOrNull;

    if (user == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.person_outline_rounded,
                      size: 44,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  SizedBox(height: 24),
                  Text(
                    'Guest Explorer',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Sign in to save projects, message owners, request custom projects, and manage your campus portfolio.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.grey[600],
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                  SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () => context.push('/login?from=${Uri.encodeComponent('/home')}'),
                      style: ElevatedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        'Sign In / Register',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final profileAsync = ref.watch(userProfileProvider);
    final isOwner = ref.watch(ownerStatusProvider);
    const appName = AppInfo.appName;

    return Scaffold(
      body: SafeArea(
        child: profileAsync.when(
          loading: () => ProfileSkeleton(),
          error: (error, _) => ProfileErrorView(
            message: 'Could not load your profile',
            onRetry: () => ref.invalidate(userProfileProvider),
          ),
          data: (profile) {
            final user = authAsync.valueOrNull;
            if (profile == null || user == null) return ProfileSkeleton();

            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(userProfileProvider),
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 20, 16, 24),
                children: [
                  ProfileHeaderCard(
                    user: user,
                    profile: profile,
                    isOwner: isOwner,
                    onEdit: () => context.push('/edit-profile'),
                  ),
                  SizedBox(height: 20),

                  // 1. Activity card
                  _ProfileExpandableCard(
                    icon: Icons.history,
                    title: 'Activity',
                    subtitle: 'Requests and tracking',
                    children: [
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.assignment_outlined,
                        title: 'My Requests',
                        subtitle: 'Track the projects you asked for',
                        onTap: () => context.push('/my-requests'),
                      ),
                    ],
                  ),

                  SizedBox(height: 16),

                  // 2. Settings card
                  _ProfileExpandableCard(
                    icon: Icons.settings_outlined,
                    title: 'Settings',
                    subtitle: 'Appearance and account session',
                    children: [
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ThemeSettingsTile(),
                      if (isOwner) ...[
                        Divider(height: 1, indent: 70, endIndent: 16),
                        NotificationsSettingsTile(),
                      ],
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.logout,
                        title: _isLoggingOut ? 'Logging out...' : 'Logout',
                        danger: true,
                        onTap: _isLoggingOut ? null : () => _confirmLogout(context, ref),
                      ),
                    ],
                  ),

                  SizedBox(height: 16),

                  // 3. More card
                  _ProfileExpandableCard(
                    icon: Icons.more_horiz,
                    title: 'More',
                    subtitle: 'Help, about and rate the app',
                    children: [
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.help_outline,
                        title: 'Help & Support',
                        subtitle: 'FAQ and a way to chat',
                        onTap: () => context.push('/help-support'),
                      ),
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.info_outline,
                        title: 'About',
                        onTap: () => context.push('/about'),
                      ),
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.star_outlined,
                        title: 'Rate $appName',
                        subtitle: 'Leave a review on Google Play',
                        onTap: () async {
                          final info = await PackageInfo.fromPlatform();
                          final packageName = info.packageName;
                          await RatingService().openPlayStoreListing(
                            packageName,
                            context,
                          );
                        },
                      ),
                    ],
                  ),

                  SizedBox(height: 16),

                  // 4. Danger zone - last block, error-colored.
                  _ProfileExpandableCard(
                    icon: Icons.warning_amber_rounded,
                    title: 'Danger zone',
                    subtitle: 'Permanent account deletion',
                    danger: true,
                    children: [
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.delete_outline,
                        title: 'Delete account',
                        subtitle: 'Remove your account and data',
                        danger: true,
                        onTap: () => context.push('/delete-account'),
                      ),
                    ],
                  ),

                  SizedBox(height: 24),
                  Center(
                    child: Text(
                      appName,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ProfileExpandableCard extends StatelessWidget {
  const _ProfileExpandableCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  /// Error-colored accent for destructive blocks (Danger zone).
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = danger ? scheme.error : scheme.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: tint, size: 22),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: danger ? tint : scheme.onSurface,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          tilePadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: EdgeInsets.zero,
          collapsedBackgroundColor: Colors.transparent,
          backgroundColor: Colors.transparent,
          children: children,
        ),
      ),
    );
  }
}
