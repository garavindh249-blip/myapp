import 'package:flutter/material.dart';


/// Swipe a chat row to the RIGHT to reply to it.
///
/// WhatsApp-style, built on Flutter's own gesture and animation APIs — no
/// third-party package, which is why [GestureDetector] carries only horizontal
/// handlers:
///
///  * The message list is a VERTICAL [ListView], so a horizontal drag does not
///    compete with scrolling, and a vertical drag wins the arena and scrolls as
///    before.
///  * Every gesture inside a bubble is an `onTap` (image, video, voice
///    play/pause, project card, retry). A tap that turns into a horizontal drag
///    is cancelled by the arena, exactly as before this wrapper existed.
class SwipeToReply extends StatefulWidget {
  /// The bubble row, translated horizontally as the user drags.
  final Widget child;

  /// Called ONCE when the drag passes the activation threshold.
  final VoidCallback? onReply;

  /// Rightward distance that arms the reply, in logical pixels.
  ///
  /// Comfortably above Flutter's ~18px touch slop so an ordinary tap can never
  /// trigger it, and well under the 100px comfortable flick distance.
  static const double triggerDistance = 56;

  /// Maximum rightward translation. The row parks here after activation and
  /// springs back to 0 otherwise.
  static const double maxOffset = 72;

  SwipeToReply({super.key, required this.child, this.onReply});

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  // Created eagerly in initState, NOT as a lazy `late final` field: with no
  // drag ever happening the animation is never touched during build, and a lazy
  // initializer would then first construct the controller inside dispose(),
  // against an already-deactivated element.
  late final AnimationController _controller;
  late final Animation<double> _curve;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 180),
    )..addListener(_repaint);
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  }

  /// Live offset while the finger is down, and the resting value otherwise.
  double _offset = 0;

  /// Animation endpoints for the current settle.
  double _from = 0;
  double _to = 0;
  bool _settling = false;

  /// Monotonic counter that invalidates in-flight settle callbacks.
  ///
  /// Every call to [_settle] and every drag start bumps this. A pending
  /// `whenCompleteOrCancel` compares the generation it captured at start against
  /// the current value and bails out when they differ, which prevents a stale
  /// park/settle from firing [_fire] after the user has begun a new gesture.
  int _settleGeneration = 0;

  bool get _enabled => widget.onReply != null;

  void _repaint() {
    if (mounted) setState(() {});
  }

  double get _currentOffset =>
      _settling ? _from + _curve.value * (_to - _from) : _offset;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onStart(DragStartDetails details) {
    if (!_enabled) return;
    // Capture the VISUAL position BEFORE flipping `_settling`: while a settle
    // is in flight, `_currentOffset` returns the curved animation value, so a
    // drag that begins mid-animation continues from where the row actually is
    // rather than snapping to the animation's target. The old order read
    // `_currentOffset` after setting `_settling = false`, which returned the
    // target (e.g. 72), leaving the circle already visible on the next drag.
    final visualOffset = _currentOffset;
    _settleGeneration++;
    _controller.stop();
    _settling = false;
    _offset = visualOffset;
  }

  void _onUpdate(DragUpdateDetails details) {
    if (!_enabled) return;
    // Clamped to >= 0: a LEFT swipe is simply ignored rather than allowed to
    // pull the row off-screen in the other direction.
    _offset = (_offset + details.delta.dx).clamp(0.0, SwipeToReply.maxOffset);
    _repaint();
  }

  void _onEnd(DragEndDetails details) {
    if (!_enabled) return;

    // A deliberate rightward flick counts as intent even if it did not travel
    // the full distance on a short, fast gesture.
    final flicked = (details.primaryVelocity ?? 0) > 300;
    final shouldReply =
        _offset >= SwipeToReply.triggerDistance || (flicked && _offset > 12);

    if (shouldReply) {
      _settle(SwipeToReply.maxOffset, fire: widget.onReply);
    } else {
      _settle(0);
    }
  }

  void _onCancel() {
    if (!_enabled) return;
    _settle(0);
  }

  /// Animates to [target], then optionally fires the callback exactly once.
  ///
  /// When [fire] is supplied, the row springs back to 0 immediately after the
  /// callback runs. Parking at [SwipeToReply.maxOffset] indefinitely was the
  /// cause of the "floating circle" bug: the reply indicator stayed fully
  /// opaque at the left of the row long after the gesture was over, looking
  /// like a stray widget disconnected from the message.
  void _settle(double target, {VoidCallback? fire}) {
    final generation = ++_settleGeneration;
    _from = _currentOffset;
    _to = target;
    _settling = true;
    _offset = target;

    _controller.forward(from: 0).whenCompleteOrCancel(() {
      if (!mounted) return;
      // A newer settle or a drag start superseded this one: do not fire the
      // reply and do not overwrite the newer state.
      if (generation != _settleGeneration) return;

      setState(() {
        _settling = false;
        _offset = target;
      });

      fire?.call();

      // Spring back to rest so the reply indicator fades out. Deferred to a
      // microtask so we do not re-enter the animation controller from inside
      // its own completion callback. The generation check protects against a
      // drag starting before the microtask runs.
      if (fire != null) {
        Future.microtask(() {
          if (!mounted) return;
          if (generation != _settleGeneration) return;
          _settle(0);
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final offset = _currentOffset;
    // Clamped so the reply indicator only fades in over the travel distance,
    // reaching full opacity exactly at the activation point.
    final progress = (offset / SwipeToReply.triggerDistance)
        .clamp(0.0, 1.0)
        .toDouble();

    // The row is widened to the full available width so the gesture surface
    // covers the empty space beside a narrow bubble. Without this the drag only
    // worked on the bubble's own pixels, which on a wide screen is a small
    // target and feels broken.
    return SizedBox(
      width: double.infinity,
      child: Stack(
        // passthrough gives the gesture layer the full width; the bubble
        // itself still sizes to its own content and stays left/right aligned
        // exactly as before.
        fit: StackFit.passthrough,
        children: [
          // Revealed underneath the row as it slides right. Absolutely
          // positioned so it adds no height to the list.
          //
          // The reply circle only paints while the row is actually displaced
          // (progress > 0). After the spring-back it is back to 0 and fully
          // transparent, so it can never linger on screen once the gesture is
          // over.
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            child: SizedBox(
              width: SwipeToReply.maxOffset,
              child: Center(
                child: Opacity(
                  opacity: progress,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      // Capped at a soft tint instead of a fully opaque primary
                      // fill: at full opacity the circle read as an avatar,
                      // which is what made the leftover indicator look like a
                      // stray piece of UI rather than a swipe affordance.
                      color: Theme.of(context).colorScheme.primary.withValues(
                        alpha: 0.18 + 0.22 * progress,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.reply,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary.withValues(
                        alpha: 0.4 + 0.6 * progress,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Translucent, so the whole row is draggable while taps still fall
          // through to the image / video / voice / card targets underneath.
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: _enabled ? _onStart : null,
            onHorizontalDragUpdate: _enabled ? _onUpdate : null,
            onHorizontalDragEnd: _enabled ? _onEnd : null,
            onHorizontalDragCancel: _enabled ? _onCancel : null,
            child: Transform.translate(
              offset: Offset(offset, 0),
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}
