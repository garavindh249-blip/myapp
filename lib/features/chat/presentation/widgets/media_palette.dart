import 'package:flutter/material.dart';

/// Colours for the content drawn INSIDE a chat bubble.
///
/// Every media bubble used to hardcode `Colors.white*` for text and icons.
/// That is correct on the purple "sent" bubble and invisible on the light
/// "received" one, which is why the same widget looked fine on one side of the
/// conversation and broken on the other. Each bubble now asks this palette
/// instead of guessing, so `isMine` is honoured in exactly one place.
///
/// [onPurple] is true when the surrounding bubble is the accent-filled (the
/// viewer's own messages) and false when it uses the theme surface (the other
/// side's messages). See `_Bubble` in `message_bubble.dart`, which owns the
/// background this mirrors.
@immutable
class MediaPalette {
  /// True when the bubble behind this content is the accent/purple bubble.
  final bool onPurple;

  /// Primary text and icons.
  final Color foreground;

  /// Secondary text: sizes, timestamps, hints.
  final Color muted;

  /// A hairline separator or track that must be visible on this background.
  final Color hairline;

  /// Background of a small icon chip sitting on this bubble.
  final Color surface;

  /// Foreground of that icon chip.
  final Color chipForeground;

  /// Progress bar / slider track.
  final Color progressTrack;

  /// Progress bar / slider filled portion.
  final Color progressValue;

  /// Secondary action (cancel, "not now") that must not compete with the main one.
  final Color quietAction;

  /// Sliders and other controls that use the ambient `disabledColor`.
  final Color disabled;

  MediaPalette._({
    required this.onPurple,
    required this.foreground,
    required this.muted,
    required this.hairline,
    required this.surface,
    required this.chipForeground,
    required this.progressTrack,
    required this.progressValue,
    required this.quietAction,
    required this.disabled,
  });

  /// Kept for callers that read `palette.onSurface` for the icon chip.
  Color get onSurface => chipForeground;

  /// The palette for [isMine], resolved against the current theme.
  factory MediaPalette.forMine(dynamic contextOrIsMine, [bool? isMineOpt]) {
    final bool isMine = isMineOpt ?? (contextOrIsMine is bool ? contextOrIsMine : true);
    final BuildContext? context = contextOrIsMine is BuildContext ? contextOrIsMine : null;

    final primary = context != null ? Theme.of(context).colorScheme.primary : const Color(0xFF4F46E5);
    final onSurface = context != null ? Theme.of(context).colorScheme.onSurface : const Color(0xFF111827);
    final onSurfaceVariant = context != null ? Theme.of(context).colorScheme.onSurfaceVariant : const Color(0xFF6B7280);
    final outlineVariant = context != null ? Theme.of(context).colorScheme.outlineVariant : const Color(0xFFD6DAE6);

    if (isMine) {
      return MediaPalette._(
        onPurple: true,
        foreground: Colors.white,
        muted: Colors.white70,
        hairline: Colors.white24,
        surface: Colors.white.withValues(alpha: 0.18),
        chipForeground: Colors.white,
        progressTrack: Colors.white24,
        progressValue: Colors.white,
        quietAction: Colors.white70,
        disabled: Colors.white24,
      );
    }
    return MediaPalette._(
      onPurple: false,
      foreground: onSurface,
      muted: onSurfaceVariant,
      hairline: outlineVariant.withValues(alpha: 0.6),
      surface: primary.withValues(alpha: 0.08),
      chipForeground: primary,
      progressTrack: outlineVariant.withValues(alpha: 0.6),
      progressValue: primary,
      quietAction: onSurfaceVariant,
      disabled: onSurfaceVariant.withValues(alpha: 0.45),
    );
  }

  /// A "light/surface" palette, used where the bubble is never accent-filled.
  factory MediaPalette.light(BuildContext context) =>
      MediaPalette.forMine(context, false);
}
