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
// CHANGED (Step 10): EnableNotificationsCard is gone. Permission is requested
// on first arrival at Home and the token is registered silently, so the Profile
// tab no longer duplicates that control.
import '../notifications/presentation/widgets/notifications_settings_tile.dart';
import 'constants/app_info.dart';
import 'presentation/widgets/profile_header_card.dart';
import 'presentation/widgets/profile_state_views.dart';
import 'presentation/widgets/theme_settings_tile.dart';

/// The Profile tab: who you are, then the way into everything else.
class ProfileTab extends ConsumerWidget {
  ProfileTab({super.key});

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

  Widget _sectionTitle(BuildContext context, String title) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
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

                  _sectionTitle(context, 'Activity'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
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
                  ),

                  SizedBox(height: 16),
                  _sectionTitle(context, 'Settings'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        ThemeSettingsTile(),
                        if (isOwner) ...[
                          Divider(height: 1, indent: 70, endIndent: 16),
                          // Owner-only diagnostic action.
                          NotificationsSettingsTile(),
                        ],
                      ],
                    ),
                  ),

                  SizedBox(height: 16),
                  _sectionTitle(context, 'More'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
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
                            // Get the app's package name and open the Play Store listing.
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
                  ),

                  SizedBox(height: 16),
                  _sectionTitle(context, 'Account'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ProfileTile(
                      icon: Icons.logout,
                      title: 'Logout',
                      danger: true,
                      onTap: () => _confirmLogout(context, ref),
                    ),
                  ),
                  SizedBox(height: 20),
                  // Google Play requires this. It is deliberately NOT
                  // hidden from the owner: the screen itself explains why
                  // the developer account cannot be deleted, which is a
                  // far better answer than a missing menu item.
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ProfileTile(
                      icon: Icons.delete_outline,
                      title: 'Delete account',
                      subtitle: 'Remove your account and data',
                      danger: true,
                      onTap: () => context.push('/delete-account'),
                    ),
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
