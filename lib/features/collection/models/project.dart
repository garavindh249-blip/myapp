import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../constants/project_constants.dart';
import 'project_image.dart';

/// A project archive reference (ZIP deliverable uploaded to Telegram).
class ProjectArchive {
  final String fileId;
  final String fileName;
  final int size;
  final String mime;

  ProjectArchive({
    required this.fileId,
    required this.fileName,
    required this.size,
    this.mime = 'application/zip',
  });

  factory ProjectArchive.fromFirestore(Map<String, dynamic> data) {
    return ProjectArchive(
      fileId: data['fileId'] as String,
      fileName: data['fileName'] as String,
      size: (data['size'] as num).toInt(),
      mime: data['mime'] as String? ?? 'application/zip',
    );
  }

  Map<String, dynamic> toFirestore() {
    return {'fileId': fileId, 'fileName': fileName, 'size': size, 'mime': mime};
  }

  bool get isValid => fileId.isNotEmpty && fileName.isNotEmpty && size > 0;
}

class Project {
  final String id;
  final String title;
  final String shortDescription;
  final String description;
  final String category;
  final String projectType;

  /// Domain / use-case tag (e.g. E-commerce). Legacy docs without the key
  /// parse as [defaultProjectDomain].
  final String domain;

  final int price;
  final String websiteUrl;
  final List<String> features;
  final List<String> technologies;

  /// Legacy flat image list: cover first, then the previews.
  ///
  /// STILL WRITTEN on save, on purpose. Verified consumers that read
  /// `images.first` as the cover: `project_card.dart`, `single_project_card.dart`,
  /// `draft_project_card.dart`, and the `ChatProjectRef` thumbnail built for the
  /// owner's inbox. Dropping the field would break them all and would also make
  /// this release impossible to revert.
  final List<ProjectImage> images;

  /// The project's main cover image, shown on the cards and the detail hero.
  ///
  /// Null when the document has no usable image at all.
  final ProjectImage? homeImage;

  /// The preview / screenshot gallery, shown only on the detail screen.
  ///
  /// Never null, may be empty. An explicitly stored EMPTY list stays empty: a
  /// project whose owner deliberately cleared the gallery must never have it
  /// silently repopulated from [images].
  final List<ProjectImage> previewImages;

  final ProjectDemoVideo? demoVideo;
  final ProjectArchive? archive;
  final bool available;
  final bool published;
  final bool isOwner;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Optional run-guide text for Windows (set by owner in the admin form).
  /// Stored as raw markdown-like text; parsed client-side into [GuideStep]s.
  final String runGuideWindows;

  /// Optional run-guide text for Ubuntu / Linux.
  final String runGuideLinux;

  /// True when the source document actually carried a `previewImages` KEY.
  ///
  /// Key presence — not emptiness — is what separates "the owner saved a
  /// project with no previews" from "this document predates previews". Only the
  /// latter falls back to `images.skip(1)`.
  ///
  /// Defaults to false for a directly constructed Project, which is what makes
  /// a hand-built instance with an empty preview list behave correctly.
  final bool hasExplicitPreviews;

  Project({
    required this.id,
    required this.title,
    required this.shortDescription,
    required this.description,
    required this.category,
    required this.projectType,
    this.domain = defaultProjectDomain,
    required this.price,
    required this.websiteUrl,
    required this.features,
    required this.technologies,
    required this.images,
    required this.demoVideo,
    required this.available,
    required this.published,
    required this.isOwner,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.runGuideWindows = '',
    this.runGuideLinux = '',
    this.homeImage,
    this.archive,
    List<ProjectImage>? previewImages,
    this.hasExplicitPreviews = false,
  }) : previewImages = previewImages ?? const <ProjectImage>[];

  /// The image the collection card and the detail hero show.
  ///
  /// Backward compatible for documents written before `homeImage` existed: falls
  /// back to the first usable legacy image. A project with no usable image has
  /// no cover, and the cards render their gradient placeholder as before.
  ProjectImage? get coverImage {
    final explicit = homeImage;
    if (explicit != null && explicit.isUsable) return explicit;
    for (final image in images) {
      if (image.isUsable) return image;
    }
    return null;
  }

  /// The preview gallery, with the legacy fallback.
  ///
  /// A stored `previewImages` list wins outright — including when it is empty.
  /// Only when the key is absent do we fall back to `images.skip(1)`, because in
  /// a legacy document `images[0]` was the cover.
  List<ProjectImage> get galleryImages {
    if (hasExplicitPreviews) return previewImages;
    if (images.isEmpty) return const <ProjectImage>[];

    final cover = coverImage;
    final start = cover == null ? 0 : 1;
    return images.skip(start).where((i) => i.isUsable).toList(growable: false);
  }

  /// Builds the legacy `images` mirror written alongside [homeImage] and
  /// [previewImages]: the COVER FIRST, then the previews, in order.
  ///
  /// Centralised so the invariant "everything reading `images.first` sees the
  /// cover" is stated once and testable, instead of being re-derived inside the
  /// upload screen.
  static List<ProjectImage> legacyImageMirror(
    ProjectImage? cover,
    List<ProjectImage> previews,
  ) {
    return List<ProjectImage>.unmodifiable([?cover, ...previews]);
  }

  /// Parses one image list, skipping anything malformed.
  ///
  /// A non-List, null, or a list containing a non-Map / unusable entry yields
  /// fewer items instead of throwing.
  static List<ProjectImage> parseImageList(Object? raw) {
    if (raw is! List) return const <ProjectImage>[];
    final out = <ProjectImage>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final image = ProjectImage.fromFirestore(
        Map<String, dynamic>.from(entry),
      );
      if (image.isUsable) out.add(image);
    }
    return List<ProjectImage>.unmodifiable(out);
  }

  static ProjectImage? parseImage(Object? raw) {
    if (raw is! Map) return null;
    final image = ProjectImage.fromFirestore(Map<String, dynamic>.from(raw));
    return image.isUsable ? image : null;
  }

  static ProjectArchive? parseArchive(Object? raw) {
    if (raw is! Map) return null;
    try {
      final archive = ProjectArchive.fromFirestore(
        Map<String, dynamic>.from(raw),
      );
      return archive.isValid ? archive : null;
    } catch (_) {
      return null;
    }
  }

  /// Never hard-casts: missing / null / blank → [defaultProjectDomain].
  static String _parseDomain(Object? raw) {
    if (raw is! String) return defaultProjectDomain;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? defaultProjectDomain : trimmed;
  }

  /// Builds a Project from a plain map.
  ///
  /// Split out of [fromFirestore] so the model is unit-testable: a
  /// `DocumentSnapshot` cannot be constructed without a live Firestore, which
  /// is why the rest of this repo tests models through plain maps.
  factory Project.fromMap(
    Map<String, dynamic> data, {
    String id = '',
    String? currentUid,
  }) {
    return Project(
      id: id,
      title: data['title'] as String,
      shortDescription: data['shortDescription'] as String,
      description: data['description'] as String,
      category: data['category'] as String,
      projectType: data['projectType'] as String,
      domain: _parseDomain(data['domain']),
      price: (data['price'] as num).toInt(),
      websiteUrl: data['websiteUrl'] as String,
      features: List<String>.from(data['features'] as List<dynamic>),
      technologies: List<String>.from(data['technologies'] as List<dynamic>),
      images: parseImageList(data['images']),
      homeImage: parseImage(data['homeImage']),
      archive: parseArchive(data['archive']),
      previewImages: data.containsKey('previewImages')
          ? parseImageList(data['previewImages'])
          : const <ProjectImage>[],
      hasExplicitPreviews: data.containsKey('previewImages'),
      demoVideo: data['demoVideo'] != null
          ? ProjectDemoVideo.fromFirestore(
              Map<String, dynamic>.from(data['demoVideo'] as Map),
            )
          : null,
      available: data['available'] as bool,
      published: data['published'] as bool,
      isOwner: data['createdBy'] == currentUid,
      createdBy: data['createdBy'] as String,
      createdAt: (data['createdAt'] as Timestamp).toDate(),
      updatedAt: (data['updatedAt'] as Timestamp).toDate(),
      runGuideWindows: data['runGuideWindows'] as String? ?? '',
      runGuideLinux: data['runGuideLinux'] as String? ?? '',
    );
  }

  factory Project.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    return Project.fromMap(
      doc.data() ?? {},
      id: doc.id,
      currentUid: FirebaseAuth.instance.currentUser?.uid ?? '',
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'title': title,
      'shortDescription': shortDescription,
      'description': description,
      'category': category,
      'projectType': projectType,
      'domain': domain,
      'price': price,
      'websiteUrl': websiteUrl,
      'features': features,
      'technologies': technologies,
      // Legacy field, still written: see [images].
      'images': images.map((i) => i.toFirestore()).toList(),
      // Omitted rather than written as null when there is no cover, so an old
      // client reading the document is not handed an explicit null.
      'homeImage': ?homeImage?.toFirestore(),
      'previewImages': previewImages.map((i) => i.toFirestore()).toList(),
      if (archive != null) 'archive': archive!.toFirestore(),
      'demoVideo': demoVideo?.toFirestore(),
      'available': available,
      'published': published,
      'createdBy': createdBy,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      if (runGuideWindows.trim().isNotEmpty) 'runGuideWindows': runGuideWindows.trim(),
      if (runGuideLinux.trim().isNotEmpty) 'runGuideLinux': runGuideLinux.trim(),
    };
  }
}
