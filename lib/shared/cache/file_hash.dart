/// FNV-1a (32-bit) hash of [value], rendered as 8 lowercase hex digits.
///
/// Extracted verbatim from the chat download naming (`downloadedFileName`) so
/// one implementation backs both the chat attachment file names and the project
/// image cache keys. The output is byte-for-byte identical to the previous
/// inline loop, which keeps already-downloaded chat files recognisable.
String stableFileHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash = (hash ^ unit) & 0xFFFFFFFF;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
