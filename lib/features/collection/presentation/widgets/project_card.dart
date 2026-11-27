import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/auth_guard.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/project.dart';
import '../../models/project_image.dart';
import '../../providers/collection_providers.dart';
import 'price_text.dart';
import 'project_image_widget.dart';

class ProjectCard extends ConsumerWidget {
  final Project project;

  ProjectCard({super.key, required this.project});

  static const ColorFilter _greyscale = ColorFilter.matrix(<double>[
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(ownerStatusProvider);
    final saved =
        ref.watch(savedProjectProvider(project.id)).valueOrNull ?? false;
    final isDraft = !project.published;
    final scheme = Theme.of(context).colorScheme;

    final image = ProjectImageWidget(
      image: project.images.isNotEmpty
          ? project.images.first
          : ProjectImage(fileId: '', thumbFileId: '', fileName: '', size: 0),
      isThumbnail: true,
      category: project.category,
      projectId: project.id,
    );

    return Card(
      margin: EdgeInsets.all(4),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: () => context.push('/project/${project.id}', extra: project),
        child: Padding(
          padding: EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    project.available
                        ? image
                        : ColorFiltered(colorFilter: _greyscale, child: image),

                    // Unavailable: greyscale image (above) + small pill.
                    if (!project.available)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: _StatusPill(
                          label: 'Unavailable',
                          background: scheme.surfaceContainerHighest,
                          foreground: scheme.onSurfaceVariant,
                        ),
                      ),

                    // Draft badge for the owner's unpublished projects.
                    if (isDraft)
                      Positioned(
                        top: !project.available ? 40 : 8,
                        left: 8,
                        child: _StatusPill(
                          label: 'Draft',
                          background: scheme.secondaryContainer,
                          foreground: scheme.onSecondaryContainer,
                        ),
                      ),

                    Positioned(
                      top: 4,
                      right: 4,
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final screenW = MediaQuery.sizeOf(context).width;
                              final circleSize = screenW < 600 ? 32.0 : 40.0;
                              return Material(
                                color: scheme.scrim.withValues(alpha: 0.35),
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () {
                                    executeWithAuth(
                                      ref: ref,
                                      context: context,
                                      type: ProtectedActionType.saveProject,
                                      entityId: project.id,
                                      onAuthenticated: () async {
                                        try {
                                          final newState = !saved;
                                          await ref.read(projectRepositoryProvider).setSaved(project.id, newState);
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                              ..clearSnackBars()
                                              ..showSnackBar(
                                                SnackBar(
                                                  content: Text(newState ? 'Saved' : 'Removed from saved'),
                                                  duration: const Duration(seconds: 2),
                                                ),
                                              );
                                          }
                                        } catch (e) {
                                          debugPrint('Could not update saved project: $e');
                                        }
                                      },
                                    );
                                  },
                                  child: SizedBox(
                                    width: circleSize,
                                    height: circleSize,
                                    child: Center(
                                      child: AnimatedScale(
                                        scale: saved ? 1.15 : 1.0,
                                        duration: const Duration(milliseconds: 150),
                                        child: Icon(
                                          saved ? Icons.bookmark : Icons.bookmark_border,
                                          size: 18,
                                          color: saved ? AppTheme.brandGold : Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),

                    // Moved away from top-right so it does not overlap saved.
                    if (isOwner)
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: _OwnerMenu(project: project),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          project.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      SizedBox(height: 3),
                      Wrap(
                        spacing: 4,
                        runSpacing: 2,
                        children: [
                          if (project.domain.isNotEmpty)
                            _MetaBadge(label: project.domain),
                          if (project.projectType.isNotEmpty)
                            _MetaBadge(label: project.projectType),
                        ],
                      ),
                      SizedBox(height: 3),
                      RupeePriceText(
                        price: project.price,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const _StatusPill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Owner-only overflow menu: Edit, Publish/Unpublish, Delete.
class _OwnerMenu extends ConsumerWidget {
  final Project project;

  const _OwnerMenu({required this.project});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.95),
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(Icons.more_vert, size: 18, color: scheme.onSurface),
        padding: EdgeInsets.zero,
        constraints: BoxConstraints(minWidth: 32, minHeight: 32),
        onPressed: () => _showMenu(context, ref),
      ),
    );
  }

  Future<void> _showMenu(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(projectRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.edit_outlined, color: Theme.of(context).colorScheme.primary),
              title: Text('Edit'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push('/upload', extra: project);
              },
            ),
            ListTile(
              leading: Icon(
                project.published
                    ? Icons.visibility_off_outlined
                    : Icons.publish_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(project.published ? 'Unpublish' : 'Publish'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                try {
                  await repo.setPublished(project.id, !project.published);
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        project.published ? 'Moved to draft' : 'Published',
                      ),
                    ),
                  );
                } catch (e) {
                  debugPrint('Could not update project publish state: $e');
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        'Could not update the project. Please try again.',
                      ),
                    ),
                  );
                }
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text('Delete'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final confirmed = await _confirmDelete(context);
                if (!confirmed) return;
                try {
                  await repo.deleteProject(project.id);
                  messenger.showSnackBar(
                    SnackBar(content: Text('Project deleted')),
                  );
                } catch (e) {
                  debugPrint('Could not delete project: $e');
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        'Could not delete the project. Please try again.',
                      ),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _confirmDelete(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete project?'),
        content: Text(
          '"${project.title}" will be permanently removed. This cannot be undone.',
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
            child: Text('Delete'),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}

class _MetaBadge extends StatelessWidget {
  final String label;

  const _MetaBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
