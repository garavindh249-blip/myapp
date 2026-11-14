import '../../../shared/cache/byte_store.dart';
import '../../../shared/cache/persistent_byte_cache.dart';

/// The app-wide byte cache for project imagery.
///
/// A platform-specific store is created: on mobile/desktop this writes into
/// the app's temporary directory (`project_images/`); on web it is a no-op
/// and the in-memory tier is the primary cache (the browser HTTP cache may
/// also cover `telegram-file` requests).
final PersistentByteCache projectImageCache = PersistentByteCache(
  store: createPlatformByteStore(folderName: 'project_images'),
);

/// Builds a canonical cache key for one project image variant.
String projectImageCacheKey(String fileId, {required bool isThumbnail}) =>
    '${fileId}_${isThumbnail ? 't' : 'f'}';

String projectImageCacheKeyFor(String fileId, {required bool isThumbnail}) =>
    projectImageCacheKey(fileId, isThumbnail: isThumbnail);
