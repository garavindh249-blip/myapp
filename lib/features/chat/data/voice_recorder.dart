import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'media_upload_service.dart';

/// Why a recording could not start or finish.
enum RecorderFailure { permissionDenied, unsupported, error }

/// Result of a finished voice note, ready to upload.
class VoiceRecording {
  final String source;

  /// Local path on mobile, `blob:` URL on web.
  final String path;

  final String fileName;
  final String mime;
  final int size;
  final int durationMs;

  VoiceRecording({
    required this.source,
    required this.path,
    required this.fileName,
    required this.mime,
    required this.size,
    required this.durationMs,
  });
}

/// Records a voice note in a container that plays on both Android and Chrome.
///
///  * Android -> AAC in MP4 (`.m4a`): plays natively everywhere on Android.
///  * Chrome  -> Opus in WebM (`.webm`): the one MediaRecorder mime Chrome
///               always supports. Chrome plays it; ExoPlayer plays it too.
///
/// Telegram accepts both `m4a` and `webm` in the audio allow-list.
///
/// Playback is verified from the receiving side (a non-zero duration reported
/// by the browser proves the container was actually decoded), not from here.
class VoiceRecorder {
  VoiceRecorder({AudioRecorder? recorder})
    : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;

  bool _recording = false;
  bool _cancelled = false;

  bool get isRecording => _recording;

  /// Asks for the microphone. Returns false when the user (or the browser)
  /// denied it, so the caller can show the friendly message.
  Future<bool> ensurePermission() async {
    try {
      return await _recorder.hasPermission();
    } catch (_) {
      return false;
    }
  }

  /// True when the current platform can encode [encoder].
  Future<bool> supportsEncoder(AudioEncoder encoder) async {
    try {
      return await _recorder.isEncoderSupported(encoder);
    } catch (_) {
      return false;
    }
  }

  AudioEncoder get encoder => kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc;

  String get fileExtension => kIsWeb ? 'webm' : 'm4a';

  String get mime => kIsWeb ? 'audio/webm' : 'audio/mp4';

  /// Starts recording into the app cache directory (mobile) or a blob URL
  /// (web, produced by `record` itself).
  Future<void> start() async {
    if (_recording) return;
    if (!await ensurePermission()) {
      throw RecorderException(RecorderFailure.permissionDenied);
    }

    if (!await supportsEncoder(encoder)) {
      throw RecorderException(RecorderFailure.unsupported);
    }

    final path = kIsWeb ? '' : await _targetPath();

    await _recorder.start(
      RecordConfig(
        encoder: encoder,
        // Voice does not need hi-fi; 32 kbps mono keeps a one-minute note
        // around 240 KB, far below the 20 MB cap.
        bitRate: 32000,
        sampleRate: 44100,
        numChannels: 1,
      ),
      path: path,
    );

    _recording = true;
    _cancelled = false;
  }

  /// Stops and returns the finished note.
  ///
  /// Throws [VoiceCancelled] when the user pressed cancel, which is the normal
  /// "discard this" path and must never surface as an error toast.
  Future<VoiceRecording> stop(int elapsedMs) async {
    if (!_recording) {
      throw RecorderException(RecorderFailure.error);
    }
    _recording = false;

    final source = await _recorder.stop();

    if (_cancelled || source == null || source.isEmpty) {
      throw VoiceCancelled();
    }

    final bytes = await readPickedFile(source);
    if (bytes.isEmpty) throw RecorderException(RecorderFailure.error);
    enforceSizeLimit(bytes.length);

    return VoiceRecording(
      source: source,
      path: source,
      fileName: 'voice_${DateTime.now().millisecondsSinceEpoch}.$fileExtension',
      mime: mime,
      size: bytes.length,
      durationMs: elapsedMs,
    );
  }

  /// Aborts and discards. Safe to call when not recording.
  Future<void> cancel() async {
    _cancelled = true;
    _recording = false;
    try {
      await _recorder.cancel();
    } catch (_) {
      // Nothing to release if the recorder never started.
    }
  }

  Future<void> dispose() => _recorder.dispose();

  Future<String> _targetPath() async {
    final dir = await getTemporaryDirectory();
    final folder = Directory('${dir.path}/chat_media');
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    return '${folder.path}/voice_${DateTime.now().millisecondsSinceEpoch}.$fileExtension';
  }
}

/// Thrown when the user discards a recording with the cancel button.
///
/// A normal outcome, never an error toast, and it lives here (not in the
/// picker) because that is where the recorder decides to abandon a take.
class VoiceCancelled implements Exception {
  VoiceCancelled();
}

/// Wrapper so the UI can `catch (e) { switch (e.failure) ... }`.
class RecorderException implements Exception {
  final RecorderFailure failure;
  RecorderException(this.failure);
}

/// User-facing text for each recorder failure.
String recorderFailureMessage(RecorderFailure failure) {
  switch (failure) {
    case RecorderFailure.permissionDenied:
      return 'Microphone is blocked. Allow microphone access in your browser '
          'settings, then tap the mic again.';
    case RecorderFailure.unsupported:
      return 'This browser cannot record audio in a supported format.';
    case RecorderFailure.error:
      return 'The recording could not be saved. Please try again.';
  }
}

/// Pairs a recorder with the running timer so the bubble can show m:ss.
class VoiceTimer {
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _ticker;

  int get elapsedMs => _stopwatch.elapsedMilliseconds;

  void start(void Function(int elapsedMs) onTick) {
    _stopwatch
      ..reset()
      ..start();
    _ticker = Timer.periodic(
      Duration(milliseconds: 200),
      (_) => onTick(_stopwatch.elapsedMilliseconds),
    );
  }

  void stop() {
    _ticker?.cancel();
    _ticker = null;
    _stopwatch.stop();
  }

  void dispose() {
    _ticker?.cancel();
    _ticker = null;
  }
}

/// "0:07" style duration label.
String formatDuration(int milliseconds) {
  final total = (milliseconds / 1000).floor().clamp(0, 359999);
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
