// Web implementation of the Blob helpers, selected by conditional import on
// `dart.library.js_interop`. Never imported on mobile, which is why this file
// is the only one allowed to use `dart:js_interop`.
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Wraps [bytes] in a Blob and returns an object URL a media element can play.
///
/// The caller owns the lifetime: call `URL.revokeObjectURL` when done. The app
/// deliberately keeps these for the session lifetime, since revoking while a
/// player still holds the blob breaks playback.
String createBlobUrl(Uint8List bytes, String mime) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  return web.URL.createObjectURL(blob);
}

/// Triggers a browser download for [bytes] without leaving Flutter.
void triggerBrowserDownload(Uint8List bytes, String fileName, String mime) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  // Revoked on the next microtask: the click has already been dispatched, but
  // leaving the object URL alive would pin the whole file in memory.
  Future<void>.microtask(() => web.URL.revokeObjectURL(url));
}
