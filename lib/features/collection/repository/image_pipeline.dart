import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image/image.dart' as img_lib;

/// Options for resizing/re-encoding an image before upload or display.
class ImageResizeOptions {
  final int maxWidth;
  final int maxHeight;
  final int quality;

  /// Re-encode even when the image already fits inside the bounds.
  ///
  /// Without it [resizeAndCompress] returns the original bytes (keeping PNG as
  /// PNG), which is right for project images but wrong for chat: a 6 MB PNG
  /// that is already small would skip compression entirely and then be
  /// rejected by the 20 MB upload cap. Defaults to `false`, so every existing
  /// caller behaves exactly as before.
  final bool alwaysReencode;

  ImageResizeOptions({
    this.maxWidth = 2000,
    this.maxHeight = 2000,
    this.quality = 85,
    this.alwaysReencode = false,
  });
}

/// Full-size variant uploaded for the detail page.
ImageResizeOptions kFullImageOptions = ImageResizeOptions(
  maxWidth: 2000,
  maxHeight: 2000,
  quality: 85,
);

/// Small variant uploaded for the grid (saves bandwidth on the free plan).
ImageResizeOptions kThumbnailOptions = ImageResizeOptions(
  maxWidth: 400,
  maxHeight: 400,
  quality: 80,
);

/// Applied when displaying an already-uploaded full image, so a 2000 px
/// upload is not decoded at full size on every detail page.
ImageResizeOptions kDisplayImageOptions = ImageResizeOptions(
  maxWidth: 1600,
  maxHeight: 1600,
  quality: 85,
);

/// Full-size variant uploaded for a CHAT photo (the full-screen viewer).
///
/// Always re-encodes so the result is always JPEG, which keeps the bubble
/// thumbnail and the viewer image consistent and predictable in size.
ImageResizeOptions kChatImageOptions = ImageResizeOptions(
  maxWidth: 1600,
  maxHeight: 1600,
  quality: 80,
  alwaysReencode: true,
);

/// Small variant uploaded for the chat bubble, so scrolling a chat with many
/// photos does not pull 1600 px images.
ImageResizeOptions kChatThumbOptions = ImageResizeOptions(
  maxWidth: 480,
  maxHeight: 480,
  quality: 80,
  alwaysReencode: true,
);

bool isPngBytes(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47;

/// Mime of the bytes produced by [resizeAndCompress] (PNG stays PNG,
/// everything else is re-encoded as JPEG).
String encodedMime(Uint8List bytes) =>
    isPngBytes(bytes) ? 'image/png' : 'image/jpeg';

/// Returns [name] with an extension matching [mime].
String withMimeExtension(String name, String mime) {
  final ext = mime == 'image/png' ? 'png' : 'jpg';
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  return '$base.$ext';
}

/// Decode → fit into maxWidth/maxHeight → re-encode.
///
/// Synchronous and pure `package:image` (no dart:ui), so it can run inside
/// an isolate on mobile. Returns the original bytes when already small enough
/// or when the image cannot be decoded.
Uint8List resizeAndCompress(Uint8List bytes, ImageResizeOptions options) {
  final decoded = img_lib.decodeImage(bytes);
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    return bytes;
  }

  final scale = [
    options.maxWidth / decoded.width,
    options.maxHeight / decoded.height,
    1.0,
  ].reduce((a, b) => a < b ? a : b);

  // Already within bounds: keep the original bytes (format preserved).
  // `alwaysReencode` overrides this so a small-but-huge PNG is still
  // compressed down to JPEG.
  if (scale >= 1.0 && !options.alwaysReencode) return bytes;

  var targetWidth = (decoded.width * scale).round();
  if (targetWidth < 1) targetWidth = 1;

  final resized = img_lib.copyResize(
    decoded,
    width: targetWidth,
    interpolation: img_lib.Interpolation.linear,
  );

  return isPngBytes(bytes)
      ? img_lib.encodePng(resized)
      : img_lib.encodeJpg(resized, quality: options.quality);
}

/// Resize/compress off the main thread:
/// * mobile — background isolate (`Isolate.run`)
/// * web — one yield to the event loop so the page keeps painting
Future<Uint8List> resizeAndCompressAsync(
  Uint8List bytes,
  ImageResizeOptions options,
) async {
  if (kIsWeb) {
    await Future<void>.delayed(Duration.zero);
    return resizeAndCompress(bytes, options);
  }
  return Isolate.run(() => resizeAndCompress(bytes, options));
}
