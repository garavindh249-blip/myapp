import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../data/project_image_cache.dart' show projectImageCache;
import '../../models/project_image.dart';
import '../widgets/project_image_widget.dart';

/// Full-screen viewer for a project's preview images.
///
/// Modelled on the existing chat viewer
/// (`features/chat/presentation/screens/image_viewer_screen.dart`), which
/// already establishes the `InteractiveViewer(minScale: 1, maxScale: 4)`
/// convention, plus double-tap zoom which `InteractiveViewer` does not provide.
///
/// SWIPE + ZOOM. The images live in a horizontal `PageView`, and each page is
/// its own `InteractiveViewer`. A `PageView` and an `InteractiveViewer` compete
/// for the same horizontal drag, so the page only claims that drag when the
/// current image is at FIT scale: while an image is zoomed in, the `PageView`
/// switches to [NeverScrollableScrollPhysics] and the zoomed image pans
/// normally without accidentally flipping pages. Zooming back out re-enables
/// swiping.
class ProjectImageViewerScreen extends StatefulWidget {
  /// The preview images to page through.
  final List<ProjectImage> images;

  /// Zero-based index of the image to show first (e.g. the tapped thumbnail).
  final int initialIndex;

  /// The project's category, used for the gradient placeholder.
  final String category;

  /// Project id used for public image proxy authorization.
  final String? projectId;

  /// Shown in the app bar; falls back to the current image's file name.
  final String? title;

  ProjectImageViewerScreen({
    super.key,
    required this.images,
    this.initialIndex = 0,
    this.category = 'Other',
    this.projectId,
    this.title,
  });

  @override
  State<ProjectImageViewerScreen> createState() =>
      _ProjectImageViewerScreenState();
}

class _ProjectImageViewerScreenState extends State<ProjectImageViewerScreen> {
  late final PageController _pageController;

  /// Index of the image currently centred in the viewport.
  late int _index;

  /// One transform controller per page, created lazily so only pages the
  /// viewer has actually shown allocate one. They are disposed in [dispose].
  final Map<int, TransformationController> _zoomControllers = {};

  /// True when the CURRENT image is zoomed in, which disables page swiping so
  /// a pan never flips the page by accident.
  bool _zoomed = false;

  /// Scale above which the current page counts as "zoomed".
  static const double _zoomedThreshold = 1.05;

  int get _lastIndex => (widget.images.length - 1).clamp(0, 1 << 30);

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, _lastIndex);
    _pageController = PageController(initialPage: _index);
    // Pre-load neighbours of the initial image so the first swipe is instant.
    unawaited(_preloadAdjacent(_index));
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final c in _zoomControllers.values) {
      c.dispose();
    }
    _zoomControllers.clear();
    super.dispose();
  }

  /// Returns the (lazily created) zoom controller for [page], wiring a listener
  /// that keeps [_zoomed] in step with the current page's scale.
  TransformationController _controllerFor(int page) {
    return _zoomControllers.putIfAbsent(page, () {
      final controller = TransformationController();
      controller.addListener(() => _onZoomChanged(page, controller));
      return controller;
    });
  }

  void _onZoomChanged(int page, TransformationController controller) {
    if (!mounted || page != _index) return;
    final zoomed = controller.value.getMaxScaleOnAxis() > _zoomedThreshold;
    if (zoomed != _zoomed) {
      // Rebuild so the PageView physics can be swapped. This fires from a
      // gesture/animation tick (not during build), so setState is safe here.
      setState(() => _zoomed = zoomed);
    }
  }

  void _onPageChanged(int page) {
    if (!mounted) return;
    final controller = _zoomControllers[page];
    final zoomed =
        controller != null && controller.value.getMaxScaleOnAxis() > _zoomedThreshold;
    setState(() {
      _index = page;
      _zoomed = zoomed;
    });
    // Pre-load adjacent images into the byte cache so the next swipe renders
    // instantly without a network round-trip.
    unawaited(_preloadAdjacent(page));
  }

  /// Fetches bytes for image indices surrounding [centerIndex] and stores them
  /// in [projectImageCache]. The fetch is fire-and-forget — any widget that
  /// later builds with one of these keys reads the cache synchronously and
  /// skips the spinner / network call entirely.
  Future<void> _preloadAdjacent(int centerIndex) async {
    final ids = <int>[];
    // Preload: immediate neighbours + one further out for fast swiping.
    for (final delta in [-2, -1, 1, 2]) {
      final id = centerIndex + delta;
      if (id >= 0 && id <= _lastIndex && !ids.contains(id)) ids.add(id);
    }

    String? token;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        token = await user.getIdToken();
      }
    } catch (_) {}

    for (final i in ids) {
      final image = widget.images[i];
      final key = '${image.fileId}_f';
      // Skip if already cached.
      if (projectImageCache.memory(key) != null) continue;
      final url = projectImageUrl(image.fileId, projectId: widget.projectId);
      if (url == null) continue;
      _fetchAndCache(url, key, token);
    }
  }

  Future<void> _fetchAndCache(
    String url,
    String key,
    String? token,
  ) async {
    try {
      final headers = <String, String>{};
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
      final resp = await http.get(Uri.parse(url), headers: headers);
      if (resp.statusCode != 200) return;
      projectImageCache.put(key, resp.bodyBytes);
    } catch (_) {
      // Don't surface cache-miss errors — the widget will retry on its own.
    }
  }

  @override
  Widget build(BuildContext context) {
    // A project with no previews should never reach here (the detail screen
    // only embeds the gallery when there is at least one image), but an empty
    // list must not crash the viewer.
    if (widget.images.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: Icon(Icons.close),
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
      );
    }

    final current = widget.images[_index];

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        // Both affordances: the explicit ✕ and the normal back arrow, so both
        // a tap and the Android system back dismiss the viewer.
        leading: IconButton(
          icon: Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title?.isNotEmpty == true
                  ? widget.title!
                  : current.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15),
            ),
            // `2 / 5`, but only when there is more than one preview to be
            // "2 of" — a bare `1 / 1` is noise.
            if (widget.images.length > 1)
              Text(
                '${_index + 1} / ${widget.images.length}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
      body: PageView.builder(
        controller: _pageController,
        // Swiping is disabled while the current image is zoomed, so a pan
        // never flips the page; at fit scale the normal horizontal swipe works.
        physics: _zoomed ? NeverScrollableScrollPhysics() : null,
        itemCount: widget.images.length,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, index) {
          return _ZoomablePage(
            key: ValueKey('viewer_page_$index'),
            image: widget.images[index],
            category: widget.category,
            projectId: widget.projectId,
            controller: _controllerFor(index),
          );
        },
      ),
      // A single obvious hint that the image is zoomable.
      bottomNavigationBar: const _ZoomHint(),
    );
  }
}

/// One image in the viewer: an [InteractiveViewer] with double-tap zoom.
///
/// The transform is owned by the parent ([ProjectImageViewerScreen]) so it can
/// tell whether the current page is zoomed and disable page swiping accordingly.
class _ZoomablePage extends StatefulWidget {
  final ProjectImage image;
  final String category;
  final String? projectId;
  final TransformationController controller;

  const _ZoomablePage({
    super.key,
    required this.image,
    required this.category,
    this.projectId,
    required this.controller,
  });

  @override
  State<_ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<_ZoomablePage>
    with SingleTickerProviderStateMixin {
  /// Created in initState: `vsync: this` is not a valid field initializer on a
  /// State.
  late final AnimationController _tapController;

  TapDownDetails? _lastTap;

  /// Focal point of the double tap currently being animated.
  Offset? _zoomOrigin;

  /// Scale before the double-tap animation started, and the one it ends on.
  double _startScale = 1;
  double _targetScale = 1;

  /// The transform at the instant the double-tap animation began. Every frame
  /// is computed from this, never from the live value.
  Matrix4? _startMatrix;

  /// Zoom used by a double tap, and the scale returned to on the next one.
  static const double _doubleTapScale = 2.5;
  static const double _minScale = 1;

  /// Whether the image is currently zoomed in. When false, panning is disabled
  /// so the parent PageView can handle horizontal drags for swiping.
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _tapController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 220),
    )..addListener(_onTick);

    widget.controller.addListener(_onTransformChanged);
    _onTransformChanged();
  }

  void _onTransformChanged() {
    final zoomed = widget.controller.value.getMaxScaleOnAxis() > 1.05;
    if (zoomed != _zoomed) {
      setState(() => _zoomed = zoomed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTransformChanged);
    _tapController.removeListener(_onTick);
    _tapController.dispose();
    super.dispose();
  }

  /// Drives the zoom one frame at a time.
  ///
  /// The matrix is rebuilt from [_startMatrix] — the matrix captured when the
  /// animation began — as `T(p) · S(f) · T(-p) · M_start`. Scaling about the
  /// tap point `p` is what keeps the pixel under the finger under the finger.
  ///
  /// Recomputing from the START matrix every frame is essential: reading the
  /// live controller value instead would multiply each frame by `f` again and
  /// the zoom would compound into nonsense within a few frames.
  ///
  /// `f` is a RATIO (1 at t=0, target/start at t=1), so the resulting
  /// `getMaxScaleOnAxis()` lands exactly on [_targetScale] when the animation
  /// finishes.
  void _onTick() {
    final origin = _zoomOrigin;
    final start = _startMatrix;
    if (origin == null || start == null || _startScale <= 0) return;

    final ratio = _targetScale / _startScale;
    final factor = 1 + (ratio - 1) * _tapController.value;

    final matrix = start.clone()
      ..translateByDouble(origin.dx, origin.dy, 0, 1)
      ..scaleByDouble(factor, factor, factor, 1)
      ..translateByDouble(-origin.dx, -origin.dy, 0, 1);

    widget.controller.value = matrix;
  }

  double get _currentScale => widget.controller.value.getMaxScaleOnAxis();

  void _handleDoubleTap() {
    final tap = _lastTap;
    if (tap == null) return;

    // Zoomed in -> return to fit. Otherwise -> zoom in around the tap point.
    final zoomingOut = _currentScale > 1.05;
    _zoomOrigin = tap.localPosition;
    _startScale = _currentScale <= 0 ? 1 : _currentScale;
    _targetScale = zoomingOut ? _minScale : _doubleTapScale;
    _startMatrix = widget.controller.value.clone();
    _tapController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (details) => _lastTap = details,
      onDoubleTap: _handleDoubleTap,
      child: Transform(
        transform: widget.controller.value,
        alignment: Alignment.center,
        child: Center(
          child: ProjectImageWidget(
            image: widget.image,
            isThumbnail: false,
            category: widget.category,
            fit: BoxFit.contain,
            projectId: widget.projectId,
          ),
        ),
      ),
    );
  }
}

class _ZoomHint extends StatelessWidget {
  const _ZoomHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Colors.black,
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.zoom_in, size: 15, color: Theme.of(context).colorScheme.onSurfaceVariant),
          SizedBox(width: 6),
          Text(
            'Pinch or double-tap to zoom',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
