// Tests for the YouTube link interpretation used by the demo-video card.
//
// Pure functions: no network, no widgets, no platform channels. The point is
// that tapping a project's video must open the CORRECT video in an external
// app, and that a malformed or non-YouTube link is handled rather than silently
// doing nothing (the original bug: the tap opened a WebView that could not play
// the page, so nothing appeared to happen).

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/data/demo_video_url.dart';

void main() {
  group('youtubeVideoId', () {
    test('reads a standard watch URL', () {
      expect(
        youtubeVideoId(
          Uri.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        ),
        'dQw4w9WgXcQ',
      );
    });

    test('reads a watch URL without www and with extra query params', () {
      expect(
        youtubeVideoId(
          Uri.parse('https://youtube.com/watch?v=dQw4w9WgXcQ&list=PL123&t=42s'),
        ),
        'dQw4w9WgXcQ',
      );
    });

    test('reads a youtu.be short URL', () {
      expect(
        youtubeVideoId(Uri.parse('https://youtu.be/dQw4w9WgXcQ')),
        'dQw4w9WgXcQ',
      );
    });

    test('reads a youtu.be URL with a timestamp', () {
      expect(
        youtubeVideoId(Uri.parse('https://youtu.be/dQw4w9WgXcQ?t=30')),
        'dQw4w9WgXcQ',
      );
    });

    test('reads a mobile watch URL', () {
      expect(
        youtubeVideoId(Uri.parse('https://m.youtube.com/watch?v=dQw4w9WgXcQ')),
        'dQw4w9WgXcQ',
      );
    });

    test('reads shorts, embed and live URLs', () {
      expect(
        youtubeVideoId(Uri.parse('https://www.youtube.com/shorts/dQw4w9WgXcQ')),
        'dQw4w9WgXcQ',
      );
      expect(
        youtubeVideoId(Uri.parse('https://www.youtube.com/embed/dQw4w9WgXcQ')),
        'dQw4w9WgXcQ',
      );
      expect(
        youtubeVideoId(Uri.parse('https://www.youtube.com/live/dQw4w9WgXcQ')),
        'dQw4w9WgXcQ',
      );
    });

    test('returns null for an id of the wrong length', () {
      expect(youtubeVideoId(Uri.parse('https://youtu.be/short')), isNull);
    });

    test('returns null for a missing v parameter', () {
      expect(
        youtubeVideoId(Uri.parse('https://www.youtube.com/watch')),
        isNull,
      );
    });

    test('returns null for a channel URL', () {
      expect(
        youtubeVideoId(Uri.parse('https://www.youtube.com/@somechannel')),
        isNull,
      );
    });

    test('returns null for a non-YouTube host', () {
      expect(
        youtubeVideoId(Uri.parse('https://example.com/watch?v=dQw4w9WgXcQ')),
        isNull,
      );
    });

    test('returns null for an unrelated scheme', () {
      expect(youtubeVideoId(Uri.parse('javascript:alert(1)')), isNull);
      expect(youtubeVideoId(Uri.parse('not a url')), isNull);
    });
  });

  group('isYouTubeHost', () {
    test('accepts the YouTube hosts', () {
      expect(
        isYouTubeHost(Uri.parse('https://www.youtube.com/watch?v=x')),
        isTrue,
      );
      expect(isYouTubeHost(Uri.parse('https://youtube.com')), isTrue);
      expect(isYouTubeHost(Uri.parse('https://m.youtube.com')), isTrue);
      expect(isYouTubeHost(Uri.parse('https://youtu.be/x')), isTrue);
      expect(
        isYouTubeHost(Uri.parse('https://youtube-nocookie.com/x')),
        isTrue,
      );
    });

    test('rejects lookalike and unrelated hosts', () {
      expect(isYouTubeHost(Uri.parse('https://notyoutube.com')), isFalse);
      expect(
        isYouTubeHost(Uri.parse('https://youtube.com.evil.test')),
        isFalse,
      );
      expect(isYouTubeHost(Uri.parse('https://example.com')), isFalse);
    });
  });

  group('youtubeTargetUri', () {
    test('normalises a youtu.be link to a watch URL', () {
      final target = youtubeTargetUri(
        Uri.parse('https://youtu.be/dQw4w9WgXcQ'),
      );
      expect(target.toString(), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
    });

    test('normalises a shorts link to a watch URL', () {
      final target = youtubeTargetUri(
        Uri.parse('https://www.youtube.com/shorts/dQw4w9WgXcQ'),
      );
      expect(target.toString(), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
    });

    test('leaves a non-video YouTube link unchanged', () {
      final channel = Uri.parse('https://www.youtube.com/@somechannel');
      expect(youtubeTargetUri(channel), channel);
    });

    test('leaves a non-YouTube link unchanged', () {
      final site = Uri.parse('https://example.com/demo');
      expect(youtubeTargetUri(site), site);
    });
  });
}
