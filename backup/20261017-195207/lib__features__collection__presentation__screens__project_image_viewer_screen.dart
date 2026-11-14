import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../models/project_image.dart';
import '../widgets/project_image_widget.dart';

/// Full-screen viewer for ONE project preview image.
///
/// Modelled on the existing chat viewer
/// (`features/chat/presentation/screens/image_viewer_screen.dart`), which
/// already establishes the `InteractiveViewer(minScale: 1, maxScale: 4)`
/// convention. What is added here is double-tap zoom, which `InteractiveViewer`
/// does not provide.
///
/// There is deliberately NO horizontal swipe between images: a `PageView` and
/// `InteractiveViewer` compete for the same horizontal drag, and panning a
/// zoomed photo is worth more than flicking between screenshots. Each image is
/// opened deliberately from its thumbnail instead.
class ProjectImageViewerScreen extends StatefulWidget {
  final ProjectImage image;

  /// The project's category, used for the gradient placeholder.
  final String category;

  /// Shown in the app bar; falls back to the file name.
  final String? title;

  /// Zero-based position of [image] in the preview gallery, used for the
  /// `2 / 5` indicator. Null hides the counter.
  final int? position;

  /// Total number of preview images, for the `2 / 5` indicator.
  final int? total;

  const ProjectImageViewerScreen({
    super.key,
    required this.image,
    this.category = 'Other',
    this.title,
    this.position,
    this.total,
  });

  @override
  State<ProjectImageViewerScreen> createState() =>
      _ProjectImageViewerScreenState();
}

class _ProjectImageViewerScreenState extends State<ProjectImageViewerScreen>
    with SingleTickerProviderStateMixin {
  final _transformController = TransformationController();

  /// Both are created in initState: `vsync: this` is not a valid field
  /// initializer on a State.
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
  static const double _maxScale = 4;

  @override
  void initState() {
    super.initState();
    _tapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onTick);
  }

  @override
  void dispose() {
    _tapController.removeListener(_onTick);
    _tapController.dispose();
    _transformController.dispose();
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

    _transformController.value = matrix;
  }

  double get _currentScale => _transformController.value.getMaxScaleOnAxis();

  void _handleDoubleTap() {
    final tap = _lastTap;
    if (tap == null) return;

    // Zoomed in -> return to fit. Otherwise -> zoom in around the tap point.
    final zoomingOut = _currentScale > 1.05;
    _zoomOrigin = tap.localPosition;
    _startScale = _currentScale <= 0 ? 1 : _currentScale;
    _targetScale = zoomingOut ? _minScale : _doubleTapScale;
    _startMatrix = _transformController.value.clone();
    _tapController.forward(from: 0);
  }

  /// Reset the zoom. Called when the route closes so re-opening the same
  /// screen always starts fitted.
  void _resetZoom() {
    _transformController.value = Matrix4.identity();
    _tapController.stop();
    _zoomOrigin = null;
    _startMatrix = null;
    _startScale = 1;
    _targetScale = 1;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        // Both affordances: the explicit ✕ and the normal back arrow, so both
        // a tap and the Android system back dismiss the viewer.
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () {
            _resetZoom();
            Navigator.of(context).maybePop();
          },
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title?.isNotEmpty == true
                  ? widget.title!
                  : widget.image.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15),
            ),
            // `2 / 5`, but only when there is more than one preview to be
            // "2 of" — a bare `1 / 1` is noise.
            if ((widget.total ?? 0) > 1 && widget.position != null)
              Text(
                '${widget.position! + 1} / ${widget.total}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
          ],
        ),
      ),
      body: GestureDetector(
        onDoubleTapDown: (details) => _lastTap = details,
        onDoubleTap: _handleDoubleTap,
        // The outer detector sees single taps only where the inner one does not
        // claim them, so a double tap never closes the viewer.
        child: InteractiveViewer(
          transformationController: _transformController,
          minScale: _minScale,
          maxScale: _maxScale,
          // `contain` inside a bounded box: the whole screenshot is visible
          // from the start and nothing important is cropped.
          child: Center(
            child: ProjectImageWidget(
              image: widget.image,
              isThumbnail: false,
              category: widget.category,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
      // A single obvious hint that the image is zoomable.
      bottomNavigationBar: const _ZoomHint(),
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
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.zoom_in, size: 15, color: AppTheme.textSecondary),
          const SizedBox(width: 6),
          Text(
            'Pinch or double-tap to zoom',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}
