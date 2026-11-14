/// Interpretation of a project's demo-video link.
///
/// A YouTube watch page cannot play inside a `webview_flutter` WebView: the
/// page sends embedding headers the WebView does not satisfy, so the old
/// in-app-browser path showed "This page could not be loaded." and the tap
/// looked like it did nothing. These helpers let the caller recognise YouTube
/// and hand the link to the YouTube app or the system browser instead.
///
/// Pure and total: no network, no platform calls, so it is unit-testable.
library;

/// True when [uri] points at a YouTube host (with or without `www.`).
///
/// Used to route ANY youtube.com / youtu.be link to an external app, even one
/// that is not a single video (a channel, a playlist, a search) — because none
/// of those render correctly in the embedded WebView either.
bool isYouTubeHost(Uri uri) {
  final host = _bareHost(uri);
  return host == 'youtube.com' ||
      host == 'm.youtube.com' ||
      host == 'music.youtube.com' ||
      host == 'youtu.be' ||
      host == 'youtube-nocookie.com';
}

/// Extracts the video id from a YouTube URL, or null when none is present.
///
/// Handles the shapes owners actually paste:
///   * https://www.youtube.com/watch?v=ID
///   * https://youtu.be/ID
///   * https://www.youtube.com/shorts/ID
///   * https://www.youtube.com/embed/ID
///   * https://www.youtube.com/live/ID
///   * https://m.youtube.com/watch?v=ID
String? youtubeVideoId(Uri uri) {
  final host = _bareHost(uri);

  if (host == 'youtu.be') {
    final segs = uri.pathSegments;
    return segs.isEmpty ? null : _validId(segs.first);
  }

  if (host != 'youtube.com' &&
      host != 'm.youtube.com' &&
      host != 'music.youtube.com' &&
      host != 'youtube-nocookie.com') {
    return null;
  }

  final segs = uri.pathSegments;
  if (segs.isNotEmpty && segs.first == 'watch') {
    return _validId(uri.queryParameters['v'] ?? '');
  }
  if (segs.length >= 2 &&
      (segs.first == 'shorts' ||
          segs.first == 'embed' ||
          segs.first == 'live' ||
          segs.first == 'v')) {
    return _validId(segs[1]);
  }
  return null;
}

/// The address the caller should actually open for [uri].
///
/// For a YouTube video this is the canonical
/// `https://www.youtube.com/watch?v=<id>` (which the YouTube app claims via an
/// intent filter, so the app opens when installed). For any other YouTube link
/// the original address is returned unchanged, so a channel/playlist still
/// opens in a browser instead of the dead WebView.
Uri youtubeTargetUri(Uri uri) {
  final id = youtubeVideoId(uri);
  if (id == null) return uri;
  return Uri.parse('https://www.youtube.com/watch?v=$id');
}

String _bareHost(Uri uri) {
  final host = uri.host.toLowerCase();
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// YouTube ids are 11 characters from `[A-Za-z0-9_-]`. Anything else is not a
/// video id and is treated as "no id" rather than passed through blindly.
final RegExp _videoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

String? _validId(String raw) {
  final id = raw.trim();
  return _videoIdPattern.hasMatch(id) ? id : null;
}
