import 'dart:typed_data';

/// Mobile/desktop stub for the web Blob helpers.
///
/// `media_source.dart` imports this file through a conditional import so that
/// `dart:js_interop` and `package:web` never reach a mobile build.
String createBlobUrl(Uint8List bytes, String mime) =>
    throw UnsupportedError('Blob URLs are web only');

void triggerBrowserDownload(Uint8List bytes, String fileName, String mime) =>
    throw UnsupportedError('Browser downloads are web only');
