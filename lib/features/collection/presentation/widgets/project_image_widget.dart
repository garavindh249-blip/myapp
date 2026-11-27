import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../../core/theme/app_theme.dart';
import '../../data/project_image_cache.dart' show projectImageCache;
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

/// Test seam: override image HTTP fetch in widget tests.
@visibleForTesting
Future<http.Response> Function(Uri url, {Map<String, String>? headers})
    projectImageHttpGet = http.get;

/// Public URL for one project image variant, or null when the file id is empty.
///
/// If `ProjectImage` ever gains a direct `url` field, prefer that here before
/// falling back to construction from `fileId`.
String? projectImageUrl(
  String fileId, {
  String purpose = 'project',
  String? projectId,
}) {
  if (fileId.isEmpty) return null;
  final buffer = StringBuffer(
    '$kFunctionsBaseUrl/telegram-file?fileId=${Uri.encodeComponent(fileId)}&purpose=$purpose',
  );
  if (projectId != null && projectId.isNotEmpty) {
    buffer.write('&projectId=${Uri.encodeComponent(projectId)}');
  }
  return buffer.toString();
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
/// resolution is enough. Disk-first via [projectImageCache.resolve], with an
/// indeterminate/progress loader and Retry behaviour on failure.
///
/// Behaviour:
///  * Empty file id  -> category gradient immediately.
///  * Cached         -> renders instantly from memory or disk cache (Image.memory).
///  * Loading        -> indeterminate or progress indicator.
///  * Error          -> category gradient + Retry button.
class ProjectImageWidget extends StatelessWidget {
  final ProjectImage image;
  final bool isThumbnail;
  final String category;
  final BoxFit fit;
  final String? projectId;
  final ValueChanged<String?>? onImageError;

  const ProjectImageWidget({
    super.key,
    required this.image,
    required this.isThumbnail,
    this.category = 'Other',
    this.fit = BoxFit.cover,
    this.projectId,
    this.onImageError,
  });

  String? get _url {
    final fileId = isThumbnail && image.thumbFileId.isNotEmpty
        ? image.thumbFileId
        : image.fileId;
    return projectImageUrl(fileId, projectId: projectId);
  }

  String get _cacheKey => isThumbnail
      ? '${image.thumbFileId.isNotEmpty ? image.thumbFileId : image.fileId}_t'
      : '${image.fileId}_f';

  @override
  Widget build(BuildContext context) {
    final url = _url;
    if (url == null) return _ImageFallback(category: category);

    // Check memory cache synchronously for instant paint
    final cachedMemory = projectImageCache.memory(_cacheKey);
    if (cachedMemory != null) {
      return Image.memory(
        cachedMemory,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        frameBuilder: (context, child, frame, sync) {
          if (sync) return child;
          return AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: child,
          );
        },
      );
    }

    return FutureBuilder<Uint8List>(
      future: projectImageCache.resolve(_cacheKey, () async {
        String? token;
        try {
          final user = FirebaseAuth.instance.currentUser;
          if (user != null) {
            token = await user.getIdToken();
          }
        } catch (_) {}

        final headers = <String, String>{};
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = 'Bearer $token';
        }

        try {
          final resp = await projectImageHttpGet(Uri.parse(url), headers: headers);
          if (resp.statusCode != 200) {
            return Uint8List(0);
          }
          return resp.bodyBytes;
        } catch (_) {
          return Uint8List(0);
        }
      }),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return isThumbnail ? const _ImageLoading() : const SizedBox.shrink();
        }
        if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
          onImageError?.call(snapshot.error?.toString());
          return _ImageFallback(
            category: category,
            onRetry: () {
              (context as Element).markNeedsBuild();
            },
          );
        }

        final bytes = snapshot.data!;
        return Image.memory(
          bytes,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          frameBuilder: (context, child, frame, sync) {
            if (sync) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: child,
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
class ProjectProgressiveImage extends StatelessWidget {
  final ProjectImage image;
  final String category;
  final BoxFit fit;
  final String? projectId;

  const ProjectProgressiveImage({
    super.key,
    required this.image,
    this.category = 'Other',
    this.fit = BoxFit.cover,
    this.projectId,
  });

  @override
  Widget build(BuildContext context) {
    final thumbFileId = image.thumbFileId.isNotEmpty ? image.thumbFileId : image.fileId;
    final fullFileId = image.fileId;

    if (fullFileId.isEmpty && thumbFileId.isEmpty) {
      return _ImageFallback(category: category);
    }

    final hasDistinctThumb = image.thumbFileId.isNotEmpty && image.thumbFileId != fullFileId;

    if (!hasDistinctThumb) {
      return ProjectImageWidget(
        image: image,
        isThumbnail: false,
        category: category,
        fit: fit,
        projectId: projectId,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ProjectImageWidget(
          image: image,
          isThumbnail: true,
          category: category,
          fit: fit,
          projectId: projectId,
        ),
        _FullImageLayer(
          image: image,
          category: category,
          fit: fit,
          projectId: projectId,
        ),
      ],
    );
  }
}

class _FullImageLayer extends StatelessWidget {
  final ProjectImage image;
  final String category;
  final BoxFit fit;
  final String? projectId;

  const _FullImageLayer({
    required this.image,
    required this.category,
    required this.fit,
    this.projectId,
  });

  @override
  Widget build(BuildContext context) {
    final url = projectImageUrl(image.fileId, projectId: projectId);
    if (url == null) return const SizedBox.shrink();

    final cacheKey = '${image.fileId}_f';
    final cachedMemory = projectImageCache.memory(cacheKey);
    if (cachedMemory != null) {
      return Image.memory(
        cachedMemory,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        frameBuilder: (context, child, frame, sync) {
          if (sync) return child;
          return AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            child: child,
          );
        },
      );
    }

    return FutureBuilder<Uint8List>(
      future: projectImageCache.resolve(cacheKey, () async {
        String? token;
        try {
          final user = FirebaseAuth.instance.currentUser;
          if (user != null) {
            token = await user.getIdToken();
          }
        } catch (_) {}

        final headers = <String, String>{};
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = 'Bearer $token';
        }

        try {
          final resp = await projectImageHttpGet(Uri.parse(url), headers: headers);
          if (resp.statusCode != 200) {
            return Uint8List(0);
          }
          return resp.bodyBytes;
        } catch (_) {
          return Uint8List(0);
        }
      }),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting ||
            snapshot.hasError ||
            !snapshot.hasData ||
            snapshot.data!.isEmpty) {
          return const SizedBox.shrink();
        }

        final bytes = snapshot.data!;
        return Image.memory(
          bytes,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          frameBuilder: (context, child, frame, sync) {
            if (sync) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
              child: child,
            );
          },
        );
      },
    );
  }
}

class _ImageLoading extends StatelessWidget {
  const _ImageLoading();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.03),
      alignment: Alignment.center,
      child: const SizedBox(
        width: 28,
        height: 28,
        child: CircularProgressIndicator(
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
      padding: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight = constraints.maxHeight;
          final isBounded = availableHeight.isFinite;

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
                  const SizedBox(height: 4),
                  const Text(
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
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.onMedia,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 48),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Retry', style: TextStyle(fontSize: 12)),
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
