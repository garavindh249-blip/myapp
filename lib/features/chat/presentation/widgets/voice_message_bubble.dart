import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../data/media_source.dart';
import '../../data/voice_recorder.dart';
import '../../models/chat_message.dart';
import 'media_palette.dart';

/// Voice-note bubble: play/pause, a scrub bar and the duration.
///
/// A browser `<audio>` element cannot send an `Authorization` header, so the
/// bytes are fetched with `http` first and played from a Blob URL on web (a
/// temp file on mobile). That also means playback cannot start before the
/// download finishes, which is why the bar shows a "Loading" state first.
class VoiceMessageBubble extends StatefulWidget {
  final String chatId;
  final ChatMessage message;
  final bool isMine;

  final double? progress;
  final bool failed;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  /// Set when the upload of THIS voice note failed, so the bubble can offer
  /// Retry instead of a play button that could never work.
  final String? error;

  VoiceMessageBubble({
    super.key,
    required this.chatId,
    required this.message,
    required this.isMine,
    this.progress,
    this.failed = false,
    this.onRetry,
    this.onCancel,
    this.error,
  });

  @override
  State<VoiceMessageBubble> createState() => _VoiceMessageBubbleState();
}

class _VoiceMessageBubbleState extends State<VoiceMessageBubble> {
  final _player = AudioPlayer();
  final _position = ValueNotifier<Duration>(Duration.zero);

  bool _loading = false;
  bool _playing = false;
  bool _ready = false;
  String? _error;
  Duration _duration = Duration.zero;

  /// What the sender recorded, used until the player reports its own duration.
  int? get _storedDurationMs => widget.message.media?.durationMs;

  @override
  void initState() {
    super.initState();
    final stored = _storedDurationMs;
    if (stored != null) _duration = Duration(milliseconds: stored);

    _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _playing = state == PlayerState.playing);
    });
    _player.onDurationChanged.listen((duration) {
      if (!mounted || duration <= Duration.zero) return;
      setState(() => _duration = duration);
    });
    _player.onPositionChanged.listen((value) => _position.value = value);
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  void dispose() {
    _position.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      return;
    }

    if (!_ready) {
      await _prepare();
      if (!mounted || !_ready) return;
    }

    // Chrome only allows playback from a user gesture, which this tap is.
    await _player.resume();
  }

  Future<void> _prepare() async {
    final media = widget.message.media;
    if (media == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final resolved = await resolvePlayableMedia(
        chatId: widget.chatId,
        fileId: media.fileId,
        mime: media.mime,
      );
      await _player.setSourceUrl(resolved.location, mimeType: media.mime);
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MediaPalette.forMine(context, widget.isMine);

    if (widget.failed) {
      return _VoiceFailed(
        palette: palette,
        onRetry: widget.onRetry,
        onCancel: widget.onCancel,
      );
    }

    final total = _duration.inMilliseconds;
    final position = _position.value.inMilliseconds;
    final fraction = total <= 0 ? 0.0 : (position / total).clamp(0.0, 1.0);
    final uploading = widget.progress != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(10, 10, 12, 10),
      child: Row(
        children: [
          _PlayButton(
            icon: _playing ? Icons.pause : Icons.play_arrow,
            loading: _loading || uploading,
            palette: palette,
            onTap: widget.progress != null ? null : _toggle,
          ),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Decorative bars: a real amplitude reading is not available on
                // web (no Web Audio analysis of the decoded stream), so this
                // shows POSITION, not loudness, and never claims otherwise.
                _Waveform(fraction: fraction, palette: palette),
                SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _error != null
                            ? 'Could not play'
                            : formatDuration(position),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _error != null
                              ? palette.onSurface
                              : palette.foreground,
                        ),
                      ),
                    ),
                    if (widget.error != null)
                      IconButton(
                        icon: Icon(
                          Icons.refresh,
                          size: 16,
                          color: palette.onSurface,
                        ),
                        tooltip: 'Retry',
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onRetry,
                      ),
                    SizedBox(width: 6),
                    Text(
                      formatDuration(total),
                      style: TextStyle(fontSize: 12, color: palette.muted),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Position bar for a voice note.
///
/// A fixed, deterministic bar pattern (derived from the index, so it never
/// changes between rebuilds) filled up to [fraction]. Reading it as a waveform
/// is a visual shorthand only — it represents playback position, not amplitude.
class _Waveform extends StatelessWidget {
  final double fraction;
  final MediaPalette palette;

  const _Waveform({required this.fraction, required this.palette});

  static const int _barCount = 26;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 26,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: List.generate(_barCount, (i) {
          // Two interleaved sine-ish patterns give a natural-looking rhythm
          // without randomness, so the bar heights are stable across rebuilds.
          final t = i / _barCount;
          final wave = (0.45 + 0.35 * _sin(t * 9.0) * _sin(t * 3.3 + 0.7))
              .clamp(0.18, 1.0);
          final played = (i + 1) / _barCount <= fraction;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 1),
              child: Align(
                alignment: Alignment.center,
                child: FractionallySizedBox(
                  heightFactor: wave,
                  child: Container(
                    decoration: BoxDecoration(
                      color: played
                          ? palette.progressValue
                          : palette.progressTrack,
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  static double _sin(double x) {
    // Small local sine so the widget needs no math import and stays cheap.
    var sum = 0.0;
    var term = x;
    for (var n = 1; n <= 6; n++) {
      sum += (n.isOdd ? 1 : -1) * term / n;
      term *= -x * x / ((2 * n) * (2 * n + 1));
    }
    return sum.clamp(-1.0, 1.0);
  }
}

class _PlayButton extends StatelessWidget {
  final IconData icon;
  final bool loading;
  final MediaPalette palette;
  final VoidCallback? onTap;

  const _PlayButton({
    required this.icon,
    required this.loading,
    required this.palette,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton.filled(
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: palette.onSurface,
          foregroundColor: palette.onPurple
              ? Theme.of(context).colorScheme.primary
              : Colors.white,
          disabledBackgroundColor: palette.disabled,
          disabledForegroundColor: palette.muted,
          shape: CircleBorder(),
        ),
        icon: loading
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(palette.foreground),
                ),
              )
            : Icon(icon, size: 22),
      ),
    );
  }
}

class _VoiceFailed extends StatelessWidget {
  final MediaPalette palette;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  const _VoiceFailed({required this.palette, this.onRetry, this.onCancel});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.mic_off_outlined, size: 18, color: palette.onSurface),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              'Voice message could not be sent',
              style: TextStyle(fontSize: 13, color: palette.foreground),
            ),
          ),
          if (onRetry != null)
            IconButton(
              icon: Icon(Icons.refresh, size: 18, color: palette.onSurface),
              tooltip: 'Retry',
              visualDensity: VisualDensity.compact,
              onPressed: onRetry,
            ),
          if (onCancel != null)
            IconButton(
              icon: Icon(Icons.close, size: 18, color: palette.quietAction),
              tooltip: 'Cancel',
              visualDensity: VisualDensity.compact,
              onPressed: onCancel,
            ),
        ],
      ),
    );
  }
}

/// Small "Voice message" preview used by the shared-media page, where the
/// bubble itself may be off-screen.
class VoiceMediaRow extends StatefulWidget {
  final String chatId;
  final ChatMediaRef media;
  final String subtitle;

  VoiceMediaRow({
    super.key,
    required this.chatId,
    required this.media,
    required this.subtitle,
  });

  @override
  State<VoiceMediaRow> createState() => _VoiceMediaRowState();
}

class _VoiceMediaRowState extends State<VoiceMediaRow> {
  final _player = AudioPlayer();
  bool _playing = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _player.onPlayerStateChanged.listen((state) {
      if (mounted) setState(() => _playing = state == PlayerState.playing);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      return;
    }
    setState(() => _busy = true);
    try {
      final resolved = await resolvePlayableMedia(
        chatId: widget.chatId,
        fileId: widget.media.fileId,
        mime: widget.media.mime,
      );
      await _player.play(
        UrlSource(resolved.location, mimeType: widget.media.mime),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Could not play this voice message.')),
          );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ms = widget.media.durationMs;
    return ListTile(
      leading: IconButton.filled(
        onPressed: _busy ? null : _toggle,
        style: IconButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          shape: CircleBorder(),
        ),
        icon: _busy
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Icon(_playing ? Icons.pause : Icons.play_arrow),
      ),
      title: Text(
        ms != null ? 'Voice message · ${formatDuration(ms)}' : 'Voice message',
      ),
      subtitle: Text(widget.subtitle),
    );
  }
}
