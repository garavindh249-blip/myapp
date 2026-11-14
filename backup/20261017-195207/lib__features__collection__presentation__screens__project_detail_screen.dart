import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/demo_url.dart';
import '../../data/demo_video_url.dart';
import '../../models/project.dart';
import '../../models/project_image.dart';
import '../../../../features/chat/presentation/screens/chat_screen.dart';
import '../../providers/collection_providers.dart';
import '../widgets/price_text.dart';
import '../widgets/project_image_gallery.dart';
import '../widgets/project_image_widget.dart';
import 'in_app_browser_screen.dart';
import 'project_image_viewer_screen.dart';

class ProjectDetailScreen extends ConsumerWidget {
  final String projectId;
  final Project? initialProject;

  const ProjectDetailScreen({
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
              const Icon(
                Icons.cloud_off,
                size: 48,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(height: 16),
              const Text('Could not load this project.'),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () =>
                    ref.invalidate(projectDetailProvider(projectId)),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _DetailBody extends ConsumerStatefulWidget {
  final Project project;

  const _DetailBody({required this.project});

  @override
  ConsumerState<_DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<_DetailBody> {
  /// Opens one preview in the full-screen zoom viewer.
  ///
  /// The viewer is pushed with the image's own position, so its `2 / 5`
  /// counter is accurate even though there is no swipe between images.
  void _openPreview(Project project, int index) {
    final previews = project.galleryImages;
    if (index < 0 || index >= previews.length) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProjectImageViewerScreen(
          image: previews[index],
          category: project.category,
          title: project.title,
          position: index,
          total: previews.length,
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

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            expandedHeight: 260,
            pinned: true,
            backgroundColor: Colors.white,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => context.pop(),
            ),
            actions: [
              IconButton(
                onPressed: () => _toggleSaved(project, saved),
                icon: Icon(
                  saved ? Icons.bookmark : Icons.bookmark_border,
                  color: saved ? Colors.white : Colors.white,
                ),
              ),
              if (isOwner)
                IconButton(
                  icon: const Icon(Icons.edit_outlined, color: Colors.white),
                  onPressed: () => context.push('/upload', extra: project),
                ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  _Gallery(project: project),
                  // Scrim so the white app-bar icons stay readable.
                  IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.35),
                            Colors.transparent,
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
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                project.title,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              RupeePriceText(
                price: project.price,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (!project.available) ...[
                const SizedBox(height: 12),
                const _Badge(
                  label: 'Currently unavailable',
                  color: Colors.grey,
                  icon: Icons.remove_circle_outline,
                ),
              ],
              const SizedBox(height: 16),
              Text(
                project.shortDescription,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppTheme.textSecondary),
              ),
              // Preview gallery. Renders nothing when the project has no
              // previews, so legacy and cover-only projects look unchanged.
              if (project.galleryImages.isNotEmpty) ...[
                const SizedBox(height: 20),
                ProjectImageGallery(
                  images: project.galleryImages,
                  category: project.category,
                  onOpen: (index) => _openPreview(project, index),
                ),
              ],
              const SizedBox(height: 24),

              if (project.demoVideo != null &&
                  project.demoVideo!.url.isNotEmpty) ...[
                _WatchDemoCard(url: project.demoVideo!.url),
                const SizedBox(height: 24),
              ],

              _SectionTitle(title: 'About This Project'),
              const SizedBox(height: 8),
              Text(
                project.description,
                style: Theme.of(context).textTheme.bodyLarge,
              ),

              if (project.features.isNotEmpty) ...[
                const SizedBox(height: 24),
                _SectionTitle(title: 'Key Features'),
                const SizedBox(height: 12),
                ...project.features.map(
                  (feature) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.check_circle,
                          size: 18,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            feature,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              if (project.technologies.isNotEmpty) ...[
                const SizedBox(height: 16),
                _SectionTitle(title: 'Technologies Used'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: project.technologies
                      .map(
                        (tech) => Chip(
                          label: Text(tech),
                          backgroundColor: AppTheme.primary.withValues(
                            alpha: 0.1,
                          ),
                          labelStyle: const TextStyle(color: AppTheme.primary),
                        ),
                      )
                      .toList(),
                ),
              ],

              const SizedBox(height: 24),
              _SectionTitle(title: 'Category & Type'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: const Icon(
                      Icons.category,
                      size: 16,
                      color: AppTheme.primary,
                    ),
                    label: Text(project.category),
                    backgroundColor: Colors.grey.shade200,
                  ),
                  Chip(
                    avatar: const Icon(
                      Icons.description,
                      size: 16,
                      color: AppTheme.primary,
                    ),
                    label: Text(project.projectType),
                    backgroundColor: Colors.grey.shade200,
                  ),
                ],
              ),

              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => openProjectChat(context, ref, project),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Message'),
                    ),
                  ),
                  // Hidden entirely when the project has no website link.
                  if (project.websiteUrl.trim().isNotEmpty) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _launch(context, project.websiteUrl),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.primary,
                          side: const BorderSide(color: AppTheme.primary),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('View Demo'),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleSaved(Project project, bool saved) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(projectRepositoryProvider).setSaved(project.id, !saved);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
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
        image: const ProjectImage(
          fileId: '',
          thumbFileId: '',
          fileName: '',
          size: 0,
        ),
        isThumbnail: false,
        category: project.category,
      );
    }

    return ProjectProgressiveImage(
      key: ValueKey('cover_${cover.fileId}'),
      image: cover,
      category: project.category,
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
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.play_circle_outline,
                  color: AppTheme.primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Watch Demo Video',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Icon(Icons.open_in_new, color: AppTheme.textSecondary),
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
        const SnackBar(content: Text('Could not open the video link.')),
      );
    }
  } on Object catch (error) {
    debugPrint('launchUrl($uri) failed: $error');
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open the video link.')),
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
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
        color: AppTheme.textPrimary,
      ),
    );
  }
}
