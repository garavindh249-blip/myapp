import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../features/chat/presentation/screens/chat_screen.dart';

import '../../../../constants/project_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/auth/auth_guard.dart';
import '../../data/demo_url.dart';
import '../../data/demo_video_url.dart';
import '../../models/project.dart';
import '../../models/project_image.dart';

import '../../providers/collection_providers.dart';
import '../../../../features/payments/presentation/widgets/purchase_button.dart';
import '../widgets/price_text.dart';
import '../widgets/project_image_gallery.dart';
import '../widgets/project_image_widget.dart';
import '../widgets/run_guide_section.dart';
import 'in_app_browser_screen.dart';
import 'project_image_viewer_screen.dart';

class ProjectDetailScreen extends ConsumerWidget {
  final String projectId;
  final Project? initialProject;

  ProjectDetailScreen({
    super.key,
    required this.projectId,
    this.initialProject,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectAsync = ref.watch(projectDetailProvider(projectId));

    Project? project;
    if (projectAsync.hasValue) {
      project = projectAsync.valueOrNull;
    } else if (initialProject != null) {
      project = initialProject;
    }

    if (project != null) {
      return _DetailBody(project: project);
    }

    if (projectAsync.hasError) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.cloud_off,
                size: 48,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              SizedBox(height: 16),
              Text('Could not load this project.'),
              SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () =>
                    ref.invalidate(projectDetailProvider(projectId)),
                icon: Icon(Icons.refresh),
                label: Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _DetailBody extends ConsumerStatefulWidget {
  final Project project;

  const _DetailBody({required this.project});

  @override
  ConsumerState<_DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<_DetailBody> {
  /// Opens the full-screen zoom viewer at the tapped image.
  ///
  /// The WHOLE gallery is handed over, not just the selected image, so the
  /// viewer can page left/right between images and its `2 / 5` counter stays
  /// accurate as the student swipes.
  void _openPreview(Project project, int index) {
    final previews = project.galleryImages;
    if (index < 0 || index >= previews.length) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProjectImageViewerScreen(
          images: previews,
          initialIndex: index,
          category: project.category,
          projectId: project.id,
          title: project.title,
        ),
      ),
    );
  }

  /// Hero image height clamped to ~30% of available viewport, between 140 and
  /// 220 dp so mobile viewports never get overwhelmed by the banner while
  /// still giving a clean preview.
  static double _heroHeight(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    return (screenH * 0.30).clamp(140.0, 220.0);
  }

  Widget _appBarButton({
    required IconData icon,
    required VoidCallback onPressed,
    Color? color,
    Color? backgroundColor,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 48,
      height: 48,
      child: Center(
        child: Material(
          color: backgroundColor ?? scheme.scrim.withValues(alpha: 0.35),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: Icon(icon, size: 18, color: color ?? AppTheme.onMedia),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    final saved =
        ref.watch(savedProjectProvider(project.id)).valueOrNull ?? false;
    final isOwner = ref.watch(ownerStatusProvider);
    final scheme = Theme.of(context).colorScheme;

    // Resume a protected action that was queued before login. `takePendingAction`
    // clears it before running, so two rebuilds (or both the detail screen and a
    // child button) can never perform the same write twice.
    final pending = ref.watch(pendingActionProvider);
    if (pending != null &&
        pending.entityId == project.id &&
        (pending.type == ProtectedActionType.saveProject ||
            pending.type == ProtectedActionType.messageOwner)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final action = takePendingAction(
          ref,
          type: pending.type,
          entityId: project.id,
        );
        if (action == null) return;
        if (!mounted) return;
        if (action.type == ProtectedActionType.saveProject) {
          _toggleSaved(project, false);
        } else if (action.type == ProtectedActionType.messageOwner) {
          openProjectChat(context, ref, project);
        }
      });
    }

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                SliverAppBar(
                  expandedHeight: _heroHeight(context),
                  pinned: true,
                  backgroundColor: scheme.surface,
                  surfaceTintColor: scheme.surface,
                  leading: _appBarButton(
                    icon: Icons.arrow_back,
                    onPressed: () => context.pop(),
                  ),
                  actions: [
                    _appBarButton(
                      icon: saved ? Icons.bookmark : Icons.bookmark_border,
                      color: saved ? AppTheme.brandGold : AppTheme.onMedia,
                      onPressed: () => executeWithAuth(
                        ref: ref,
                        context: context,
                        type: ProtectedActionType.saveProject,
                        entityId: project.id,
                        onAuthenticated: () => _toggleSaved(project, saved),
                      ),
                    ),
                    if (isOwner)
                      _appBarButton(
                        icon: Icons.edit_outlined,
                        onPressed: () =>
                            context.push('/upload', extra: project),
                      ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Gallery(project: project),
                        // Scrim so overlay icons stay readable on imagery.
                        IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  scheme.scrim.withValues(alpha: 0.35),
                                  scheme.scrim.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              body: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.title,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: scheme.onSurface,
                          ),
                    ),
                    SizedBox(height: 6),
                    RupeePriceText(
                      price: project.price,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _metaChip(
                          context,
                          projectCategoryLabel(project.category),
                          icon: Icons.label_outline,
                        ),
                        _metaChip(
                          context,
                          project.projectType,
                          icon: Icons.code,
                        ),
                      ],
                    ),
                    if (project.category == 'Template') ...[
                      SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              kTemplateCategoryHelper,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ],
                    SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          // Opening the conversation is free for guests; Send
                          // inside it is the protected action.
                          onPressed: () =>
                              openProjectChat(context, ref, project),
                          icon: Icon(Icons.chat_bubble_outline, size: 18),
                          label: Text('Message'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        if (project.websiteUrl.trim().isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: () =>
                                _launch(context, project.websiteUrl),
                            icon: Icon(Icons.open_in_new, size: 18),
                            label: Text('View Demo'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                      ],
                    ),
                    if (!project.available) ...[
                      SizedBox(height: 12),
                      _Badge(
                        label: 'Currently unavailable',
                        color: scheme.onSurfaceVariant,
                        icon: Icons.remove_circle_outline,
                      ),
                    ],
                    SizedBox(height: 16),
                    _ExpandableShortDescription(description: project.shortDescription),
                    SizedBox(height: 16),
                    _SellerInfoSection(createdBy: project.createdBy),
                    SizedBox(height: 16),
                    _DeliveryArchiveSection(archive: project.archive, price: project.price),
                    // Preview gallery. Renders nothing when the project has no
                    // previews, so legacy and cover-only projects look unchanged.
                    if (project.galleryImages.isNotEmpty) ...[
                      SizedBox(height: 20),
                      ProjectImageGallery(
                        images: project.galleryImages,
                        category: project.category,
                        projectId: project.id,
                        onOpen: (index) => _openPreview(project, index),
                      ),
                    ],
                    SizedBox(height: 24),

                    if (project.demoVideo != null &&
                        project.demoVideo!.url.isNotEmpty) ...[
                      _WatchDemoCard(url: project.demoVideo!.url),
                      SizedBox(height: 24),
                    ],

                    _SectionTitle(title: 'About This Project'),
                    SizedBox(height: 8),
                    _ExpandableDescription(description: project.description),

                    if (project.features.isNotEmpty) ...[
                      SizedBox(height: 24),
                      _SectionTitle(title: 'Key Features'),
                      SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: project.features.map((feature) {
                          return Container(
                            constraints: const BoxConstraints(minHeight: 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.check_circle_outline, size: 16, color: scheme.primary),
                                SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    feature,
                                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],

                    if (project.technologies.isNotEmpty) ...[
                      SizedBox(height: 16),
                      _SectionTitle(title: 'Technologies Used'),
                      SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: project.technologies
                            .map((tech) => _metaChip(context, tech))
                            .toList(),
                      ),
                    ],

                    SizedBox(height: 24),
                    RunGuideSection(
                      runGuideWindows: project.runGuideWindows,
                      runGuideLinux: project.runGuideLinux,
                      onMessageUs: (ctx, _) => openProjectChat(
                        ctx,
                        ref,
                        project,
                        intent: ProjectChatIntent.runHelp,
                      ),
                    ),

                    SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
          _StickyPurchaseBar(project: project, isOwner: isOwner),
        ],
      ),
    );
  }

  Widget _metaChip(BuildContext context, String label, {IconData? icon}) {
    final scheme = Theme.of(context).colorScheme;
    return Chip(
      avatar: icon == null ? null : Icon(icon, size: 16, color: scheme.primary),
      label: Text(label),
      backgroundColor: scheme.surfaceContainer,
      labelStyle: TextStyle(color: scheme.onSurface),
      side: BorderSide(color: scheme.outlineVariant),
      shape: const StadiumBorder(),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  Future<void> _toggleSaved(Project project, bool saved) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final newState = !saved;
      await ref.read(projectRepositoryProvider).setSaved(project.id, newState);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(newState ? 'Saved' : 'Removed from saved'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      debugPrint('Could not update saved project: $e');
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not update saved projects. Please try again.'),
        ),
      );
    }
  }
}

class _ExpandableDescription extends StatefulWidget {
  final String description;

  const _ExpandableDescription({required this.description});

  @override
  State<_ExpandableDescription> createState() => _ExpandableDescriptionState();
}

class _ExpandableDescriptionState extends State<_ExpandableDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectionArea(
            child: Text(
              widget.description,
              maxLines: _expanded ? null : 6,
              overflow: _expanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          if (widget.description.length > 250 ||
              '\n'.allMatches(widget.description).length > 5) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(_expanded ? 'Show less' : 'Read more'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExpandableShortDescription extends StatefulWidget {
  final String description;

  const _ExpandableShortDescription({required this.description});

  @override
  State<_ExpandableShortDescription> createState() => _ExpandableShortDescriptionState();
}

class _ExpandableShortDescriptionState extends State<_ExpandableShortDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.description,
          maxLines: _expanded ? null : 3,
          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        if (widget.description.length > 120 || '\n'.allMatches(widget.description).length > 2) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(_expanded ? 'Show less' : 'Read more'),
          ),
        ],
      ],
    );
  }
}

class _StickyPurchaseBar extends StatelessWidget {
  final Project project;
  final bool isOwner;

  const _StickyPurchaseBar({required this.project, required this.isOwner});

  @override
  Widget build(BuildContext context) {
    final action = isOwner
        ? SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton.icon(
              onPressed: () => context.push('/upload', extra: project),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit project'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                shape: const RoundedRectangleBorder(
                  borderRadius: AppTheme.brMd,
                ),
              ),
            ),
          )
        : PurchaseButton(
            projectId: project.id,
            projectTitle: project.title,
            amountLabel: '₹${project.price}',
            isDisabled: !project.available,
          );

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
            top: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        child: action,
      ),
    );
  }
}

/// Hero image: the project's COVER only.
///
/// Previews live in [ProjectImageGallery] in the scrollable body, so the two
/// are never mixed. A project with no cover renders the category gradient, as
/// it always has.
class _Gallery extends StatelessWidget {
  final Project project;

  const _Gallery({required this.project});

  @override
  Widget build(BuildContext context) {
    final cover = project.coverImage;
    if (cover == null) {
      return ProjectImageWidget(
        image: ProjectImage(fileId: '', thumbFileId: '', fileName: '', size: 0),
        isThumbnail: false,
        category: project.category,
        projectId: project.id,
      );
    }

    return ProjectProgressiveImage(
      key: ValueKey('cover_${cover.fileId}'),
      image: cover,
      category: project.category,
      projectId: project.id,
    );
  }
}

/// Opens the demo video link. Video playback/upload arrives with chat media.
class _WatchDemoCard extends StatelessWidget {
  final String url;

  const _WatchDemoCard({required this.url});

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: () => _launch(context, url),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.play_circle_outline,
                  color: Theme.of(context).colorScheme.primary,
                  size: 28,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Watch Demo Video',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Icon(
                Icons.open_in_new,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a project's live demo or demo video.
///
/// Two link kinds need two different handlers:
///
///   * A YouTube link (video, short, channel) is handed to an external app.
///     A YouTube watch page refuses to play inside a `webview_flutter` WebView,
///     which is why tapping the video appeared to do NOTHING before. Opening
///     the canonical watch URL with [LaunchMode.externalApplication] lets
///     Android route it to the installed YouTube app, and to the browser when
///     YouTube is not installed.
///   * Any other address is opened in the in-app browser, as before.
///
/// A scheme-less address is normalised by [parseDemoUrl] (a bare `example.com`
/// gets `https://`). Invalid addresses and launch failures are surfaced with a
/// snackbar — an error is never swallowed silently.
Future<void> _launch(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);

  switch (parseDemoUrl(url)) {
    case DemoUrlInvalid(:final message):
      messenger.showSnackBar(SnackBar(content: Text(message)));
    case DemoUrlOk(:final uri):
      if (isYouTubeHost(uri)) {
        await _openExternally(messenger, youtubeTargetUri(uri));
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InAppBrowserScreen(url: uri, title: uri.host),
        ),
      );
  }
}

/// Launches [uri] in another app, reporting a failure instead of ignoring it.
Future<void> _openExternally(ScaffoldMessengerState messenger, Uri uri) async {
  try {
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not open the video link.')),
      );
    }
  } on Object catch (error) {
    debugPrint('launchUrl($uri) failed: $error');
    messenger.showSnackBar(
      SnackBar(content: Text('Could not open the video link.')),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const _Badge({required this.label, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.bold,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

class _SellerInfoSection extends StatelessWidget {
  final String createdBy;

  const _SellerInfoSection({required this.createdBy});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: const Icon(Icons.person_outline),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Project Creator',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  createdBy.isNotEmpty ? 'Community Author' : 'Project Owner',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DeliveryArchiveSection extends StatelessWidget {
  final ProjectArchive? archive;
  final int price;

  const _DeliveryArchiveSection({required this.archive, required this.price});

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasValidArchive = archive != null && archive!.isValid;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_zip_outlined, color: scheme.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Deliverable & Delivery',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (hasValidArchive) ...[
            Text(
              'Archive: ${archive!.fileName} (${_formatBytes(archive!.size)})',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              price > 0
                  ? 'Includes full source code and run guides. Download available after successful purchase verification.'
                  : 'Includes full source code and run guides. Free access and download available.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ] else ...[
            Text(
              price > 0
                  ? 'Paid project deliverable managed via direct verification and secure download.'
                  : 'Free project access and run guide instructions provided.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
