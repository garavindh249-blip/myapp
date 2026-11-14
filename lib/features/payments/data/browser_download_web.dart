// Web implementation of the browser download helper, selected by conditional
// import on `dart.library.js_interop`. Never imported on mobile, which is why
// this file is the only one in the payments feature allowed to use
// `dart:js_interop`.
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Triggers a normal browser download of [bytes] named [fileName].
///
/// The purchased archive is fetched by the app (through `project-download`,
/// which authorises the caller server-side) and then handed to the browser: a
/// Blob URL is clicked through a hidden anchor and revoked on the next
/// microtask, so the file is not pinned in memory. This is the same mechanism
/// the chat media downloader uses, so "download a file" behaves identically
/// everywhere in the app.
void downloadBytesInBrowser(Uint8List bytes, String fileName, String mime) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  Future<void>.microtask(() => web.URL.revokeObjectURL(url));
}
