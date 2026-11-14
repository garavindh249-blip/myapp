import 'dart:typed_data';

/// Mobile/desktop stub for the browser download helper.
///
/// `project_download_service.dart` imports this file through a conditional
/// import so that `dart:js_interop` and `package:web` never reach a mobile
/// build. On every non-web platform the web branch is unreachable, so this
/// stub exists only to satisfy the compiler.
void downloadBytesInBrowser(Uint8List bytes, String fileName, String mime) =>
    throw UnsupportedError('Browser downloads are web only');
