class ProjectImage {
  final String fileId;
  final String thumbFileId;
  final String fileName;
  final int size;

  ProjectImage({
    required this.fileId,
    required this.thumbFileId,
    required this.fileName,
    required this.size,
  });

  /// Tolerant parser: every field is optional and defensively cast.
  ///
  /// The original used hard casts (`data['fileId'] as String`), which threw on
  /// a missing key and took the whole project document down with it. These maps
  /// are client-written and can be hand-edited, so a partially written entry
  /// must degrade to empty strings instead of throwing.
  factory ProjectImage.fromFirestore(Map<String, dynamic> data) {
    final fileId = data['fileId'];
    final thumbFileId = data['thumbFileId'];
    final fileName = data['fileName'];
    final size = data['size'];
    return ProjectImage(
      fileId: fileId is String ? fileId : '',
      thumbFileId: thumbFileId is String ? thumbFileId : '',
      fileName: fileName is String ? fileName : '',
      size: size is num ? size.toInt() : 0,
    );
  }

  /// True when this entry references an upload that actually exists.
  ///
  /// A map with no `fileId` renders the gradient placeholder, which is a valid
  /// state for the cover but is NOT a usable gallery entry.
  bool get isUsable => fileId.isNotEmpty;

  Map<String, dynamic> toFirestore() {
    return {
      'fileId': fileId,
      'thumbFileId': thumbFileId,
      'fileName': fileName,
      'size': size,
    };
  }
}

class ProjectDemoVideo {
  /// Always 'link' — demo videos are link-only (no upload/playback).
  final String type;
  final String url;

  ProjectDemoVideo({required this.url, this.type = 'link'});

  factory ProjectDemoVideo.fromFirestore(Map<String, dynamic> data) {
    return ProjectDemoVideo(
      url: data['url'] as String? ?? '',
      type: data['type'] as String? ?? 'link',
    );
  }

  Map<String, dynamic> toFirestore() => {'type': type, 'url': url};

  bool get isLink => type == 'link';
}
