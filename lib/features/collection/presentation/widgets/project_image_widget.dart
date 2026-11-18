import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../models/project_image.dart';

/// Base URL of the deployed Firebase Functions project.
///
/// ⚠️ UPDATE THIS to match your backend deployment. It is the shared host for
/// every edge function the app calls:
///
///   * `$kFunctionsBaseUrl/telegram-upload` — the owner-only uploader used by
///     `project_upload_screen.dart` for cover images, previews and the ZIP
///     archive.
///   * `$kFunctionsBaseUrl/telegram-file?id=<fileId>` — the image streaming
///     endpoint used below by [projectImageUrl].
///
/// A wrong host here is the most common cause of an infinite loading spinner:
/// the request goes out, nothing valid comes back, and without an errorBuilder
/// the UI can only keep spinning. It is also why `project_upload_screen.dart`
/// fails to compile if this constant is renamed or removed — the uploader
/// references it by name in its `show` clause.
String kFunctionsBaseUrl =
    'https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1';

/// Public URL for one project image variant, or null when the file id is empty.
///
/// If `ProjectImage` ever gains a direct `url` field, prefer that here before
/// falling back to construction from `fileId`.
String? projectImageUrl(String fileId, {String purpose = 'project'}) {
  if (fileId.isEmpty) return null;
  return '$kFunctionsBaseUrl/telegram-file?fileId=${Uri.encodeComponent(fileId)}&purpose=$purpose';
}

/// Deterministic gradient per category, used as the fallback surface whenever
/// an image is missing, still loading with no thumbnail to show, or failed.
LinearGradient _gradientFor(String category) {
  const palettes = <List<Color>>[
    [Color(0xFF5B8DEF), Color(0xFF8B5FEF)],
    [Color(0xFF8B5FEF), Color(0xFFEF5FAB)],
    [Color(0xFF10B981), Color(0xFF3B82F6)],
    [Color(0xFFF59E0B), Color(0xFFEF4444)],
    [Color(0xFF06B6D4), Color(0xFF3B82F6)],
  ];
  final pair = palettes[category.hashCode.abs() % palettes.length];
  return LinearGradient(
    colors: pair,
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Single-variant image surface used for thumbnails and anywhere else one
/// resolution is enough.
///
/// Behaviour:
///  * Empty file id  -> category gradient immediately (no spinner ever shown).
///  * Loading        -> spinner with determinate progress when byte totals
///                      are known, indeterminate otherwise.
///  * Error          -> category gradient + Retry button.
///  * Success        -> fades in over 220 ms.
class ProjectImageWidget extends StatefulWidget {
  final ProjectImage image;
  final bool isThumbnail;
  final String category;
  final BoxFit fit;
  final ValueChanged<String?>? onImageError;

  ProjectImageWidget({
    super.key,
    required this.image,
    required this.isThumbnail,
    this.category = 'Other',
    this.fit = BoxFit.cover,
    this.onImageError,
  });

  @override
  State<ProjectImageWidget> createState() => _ProjectImageWidgetState();
}

class _ProjectImageWidgetState extends State<ProjectImageWidget> {
  /// Bumped by Retry to force a fresh network request (new widget key resets
  /// Flutter's per-provider failure state).
  int _attempt = 0;

  String? _url() {
    final image = widget.image;
    final fileId = widget.isThumbnail && image.thumbFileId.isNotEmpty
        ? image.thumbFileId
        : image.fileId;
    return projectImageUrl(fileId);
  }

  @override
  Widget build(BuildContext context) {
    final url = _url();
    if (url == null) return _ImageFallback(category: widget.category);

    return FutureBuilder<String?>(
      future: FirebaseAuth.instance.currentUser?.getIdToken(),
      builder: (context, snap) {
        final token = snap.data;
        if (snap.connectionState == ConnectionState.waiting) {
          return widget.isThumbnail
              ? const _ImageLoading()
              : const SizedBox.shrink();
        }
        if (token == null || token.isEmpty) {
          return _ImageFallback(category: widget.category);
        }
        final headers = <String, String>{'Authorization': 'Bearer $token'};
        return Image.network(
          url,
          headers: headers,
          key: ValueKey('$url#$_attempt'),
          fit: widget.fit,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, sync) {
            if (sync) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: child,
            );
          },
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return _ImageLoading(progress: progress);
          },
          errorBuilder: (context, error, stack) {
            widget.onImageError?.call(error.toString());
            return _ImageFallback(
              category: widget.category,
              onRetry: () => setState(() => _attempt++),
            );
          },
        );
      },
    );
  }
}

/// Progressive loader: shows the (small, fast) thumbnail as a backdrop while
/// the full-resolution image streams in, then fades the full image over the
/// thumbnail.
///
/// Behaviour:
///  * No usable ids      -> category gradient.
///  * Thumb loaded first -> visible immediately.
///  * Full loading       -> thumb stays visible; nothing else.
///  * Full loaded        -> fades in over 300 ms.
///  * Full error         -> keep the thumb if present, else gradient + Retry.
class ProjectProgressiveImage extends StatefulWidget {
  final ProjectImage image;
  final String category;
  final BoxFit fit;

  ProjectProgressiveImage({
    super.key,
    required this.image,
    this.category = 'Other',
    this.fit = BoxFit.cover,
  });

  @override
  State<ProjectProgressiveImage> createState() =>
      _ProjectProgressiveImageState();
}

class _ProjectProgressiveImageState extends State<ProjectProgressiveImage> {
  int _attempt = 0;

  @override
  Widget build(BuildContext context) {
    final image = widget.image;
    final fullUrl = projectImageUrl(image.fileId);
    final thumbFileId = image.thumbFileId.isNotEmpty
        ? image.thumbFileId
        : image.fileId;
    final thumbUrl = projectImageUrl(thumbFileId);

    if (fullUrl == null && thumbUrl == null) {
      return _ImageFallback(category: widget.category);
    }

    final hasDistinctThumb = thumbUrl != null && thumbUrl != fullUrl;

    return FutureBuilder<String?>(
      future: FirebaseAuth.instance.currentUser?.getIdToken(),
      builder: (context, snap) {
        final token = snap.data;
        if (snap.connectionState == ConnectionState.waiting) {
          return hasDistinctThumb
              ? _ImageFallback(category: widget.category)
              : const _ImageLoading();
        }
        if (token == null || token.isEmpty) {
          return _ImageFallback(category: widget.category);
        }
        final headers = <String, String>{'Authorization': 'Bearer $token'};
        return Stack(
          fit: StackFit.expand,
          children: [
            if (hasDistinctThumb)
              Image.network(
                thumbUrl,
                headers: headers,
                key: ValueKey('thumb:$thumbUrl#$_attempt'),
                fit: widget.fit,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, sync) {
                  if (sync || frame != null) return child;
                  return const SizedBox.shrink();
                },
                errorBuilder: (_, _, _) =>
                    _ImageFallback(category: widget.category),
              ),
            if (fullUrl != null)
              Image.network(
                fullUrl,
                headers: headers,
                key: ValueKey('full:$fullUrl#$_attempt'),
                fit: widget.fit,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, sync) {
                  if (sync) return child;
                  return AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                    child: child,
                  );
                },
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return hasDistinctThumb
                      ? const SizedBox.shrink()
                      : _ImageLoading(progress: progress);
                },
                errorBuilder: (context, error, stack) {
                  if (hasDistinctThumb) {
                    return const SizedBox.shrink();
                  }
                  return _ImageFallback(
                    category: widget.category,
                    onRetry: () => setState(() => _attempt++),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class _ImageLoading extends StatelessWidget {
  final ImageChunkEvent? progress;

  const _ImageLoading({this.progress});

  @override
  Widget build(BuildContext context) {
    final expected = progress?.expectedTotalBytes;
    final loaded = progress?.cumulativeBytesLoaded;
    final value = (expected != null && expected > 0 && loaded != null)
        ? loaded / expected
        : null;

    return Container(
      color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.03),
      alignment: Alignment.center,
      child: SizedBox(
        width: 28,
        height: 28,
        child: CircularProgressIndicator(
          value: value,
          strokeWidth: 2.5,
          color: AppTheme.primary,
        ),
      ),
    );
  }
}

class _ImageFallback extends StatelessWidget {
  final String category;
  final VoidCallback? onRetry;

  const _ImageFallback({required this.category, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(gradient: _gradientFor(category)),
      alignment: Alignment.center,
      padding: EdgeInsets.all(8),
      // Thumbnails can be very short (e.g. 72-80 px), so the fallback must
      // adapt to its box instead of always rendering the full column. This
      // is what previously caused "RenderFlex overflowed" in small cards.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight = constraints.maxHeight;
          final isBounded = availableHeight.isFinite;

          // Drop optional parts when there is not enough vertical room.
          final showLabel = !isBounded || availableHeight >= 48;
          final showRetry =
              onRetry != null && (!isBounded || availableHeight >= 124);

          final iconSize = isBounded && availableHeight < 48
              ? (availableHeight * 0.55).clamp(14.0, 26.0)
              : 26.0;

          return FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.image_not_supported_outlined,
                  color: AppTheme.onMediaMuted,
                  size: iconSize,
                ),
                if (showLabel) ...[
                  SizedBox(height: 4),
                  Text(
                    'Preview unavailable',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.onMedia,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (showRetry) ...[
                  SizedBox(height: 6),
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.onMedia,
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 48),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text('Retry', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
