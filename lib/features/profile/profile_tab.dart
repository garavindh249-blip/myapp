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
class ProfileTab extends ConsumerWidget {
  const ProfileTab({super.key});

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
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

    try {
      // Only signs out of Firebase and Google. The users/{uid} document is
      // left in place on purpose.
      await ref.read(authControllerProvider).signOut();
      // The router's auth listener redirects to /login on its own.
    } on AuthException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Could not log out. Please try again.')),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(userProfileProvider);
    final authAsync = ref.watch(authStateProvider);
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
                    subtitle: 'Requests, saved and purchases',
                    children: [
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.assignment_outlined,
                        title: 'My Requests',
                        subtitle: 'Track the projects you asked for',
                        onTap: () => context.push('/my-requests'),
                      ),
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.bookmark_border,
                        title: 'Saved Projects',
                        subtitle: 'Projects you saved',
                        onTap: () => context.push('/saved-projects'),
                      ),
                      Divider(height: 1, indent: 70, endIndent: 16),
                      ProfileTile(
                        icon: Icons.shopping_bag_outlined,
                        title: 'My Purchases',
                        subtitle: 'Projects you bought',
                        onTap: () => context.push('/my-purchases'),
                      ),
                    ],
                  ),

                  SizedBox(height: 16),

                  // 2. Settings card
                  _ProfileExpandableCard(
                    icon: Icons.settings_outlined,
                    title: 'Settings',
                    subtitle: 'Appearance, logout and account',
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
                        title: 'Logout',
                        danger: true,
                        onTap: () => _confirmLogout(context, ref),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Divider(height: 1),
                      ),
                      SizedBox(height: 4),
                      ProfileTile(
                        icon: Icons.delete_outline,
                        title: 'Delete account',
                        subtitle: 'Remove your account and data',
                        danger: true,
                        onTap: () => context.push('/delete-account'),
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
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
        ),
        child: ExpansionTile(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: scheme.primary, size: 22),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              color: scheme.onSurfaceVariant,
            ),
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
