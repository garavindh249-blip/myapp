import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:image_picker/image_picker.dart';

import '../../../../constants/project_constants.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../models/project.dart';
import '../../models/project_image.dart';
import '../../repository/image_pipeline.dart';
import '../../providers/collection_providers.dart';
import '../widgets/image_preview_list.dart';
import '../widgets/project_image_widget.dart'
    show ProjectImageWidget, kFunctionsBaseUrl;
import '../widgets/run_guide_section.dart';

/// One row of the image list: either already uploaded ([uploaded] set) or a
/// locally picked image waiting to be uploaded on save.
class _ImageEntry {
  final ProjectImage? uploaded;
  final Uint8List? full;
  final Uint8List? thumb;
  final String name;

  /// Non-null after a failed upload, cleared on retry. Holds the message so
  /// the row can show it and offer a Retry action.
  String? error;

  _ImageEntry.uploaded(ProjectImage image)
    : uploaded = image,
      full = null,
      thumb = null,
      name = image.fileName;

  _ImageEntry.pending({
    required Uint8List this.full,
    required Uint8List this.thumb,
    required this.name,
  }) : uploaded = null;

  bool get isPending => uploaded == null;
}

class ProjectUploadScreen extends ConsumerStatefulWidget {
  final Project? editingProject;

  ProjectUploadScreen({super.key, this.editingProject});

  @override
  ConsumerState<ProjectUploadScreen> createState() =>
      _ProjectUploadScreenState();
}

class _ProjectUploadScreenState extends ConsumerState<ProjectUploadScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _shortDescriptionController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _websiteController = TextEditingController();
  final _priceController = TextEditingController();
  final _technologiesController = TextEditingController();
  final _runGuideWindowsController = TextEditingController();
  final _runGuideLinuxController = TextEditingController();
  final _demoVideoUrlController = TextEditingController();
  final _featuresController = TextEditingController();

  String? _category;
  String? _type;
  String _domain = defaultProjectDomain;
  bool _available = true;
  bool _published = true;
  bool _saving = false;
  bool _picking = false;
  bool _pickingCover = false;
  bool _pickingArchive = false;
  bool _showRunGuidePreview = false;
  int _runGuideWindowsChars = 0;
  int _runGuideLinuxChars = 0;
  String? _saveStatus;

  /// The project archive (index.zip deliverable).
  ProjectArchive? _archive;
  Uint8List? _archiveBytes;
  String? _archiveError;

  /// The single cover image. Null until one is picked.
  ///
  /// Separate from [_previewEntries] on purpose: the cover is what the cards and
  /// the detail hero show, and it is never auto-added to the gallery.
  _ImageEntry? _homeEntry;

  /// The preview / screenshot gallery, 0..[maxPreviewImages].
  final _previewEntries = <_ImageEntry>[];

  late final String _initialTitle;
  late final String _initialShortDescription;
  late final String _initialDescription;
  late final String? _initialCategory;
  late final String? _initialType;
  late final String _initialDomain;
  late final String _initialPrice;
  late final String _initialWebsite;
  late final String _initialDemoVideoUrl;
  late final bool _initialAvailable;
  late final bool _initialPublished;
  late final ProjectArchive? _initialArchive;
  late final _ImageEntry? _initialHomeEntry;
  late final List<_ImageEntry> _initialPreviewEntries;
  late final String _initialFeatures;
  late final String _initialTechnologies;
  late final String _initialRunGuideWindows;
  late final String _initialRunGuideLinux;

  bool _isDialogShowing = false;
  bool _forcePop = false;

  bool get _isDirty {
    if (_titleController.text != _initialTitle) return true;
    if (_shortDescriptionController.text != _initialShortDescription) return true;
    if (_descriptionController.text != _initialDescription) return true;
    if (_category != _initialCategory) return true;
    if (_type != _initialType) return true;
    if (_domain != _initialDomain) return true;
    if (_priceController.text != _initialPrice) return true;
    if (_websiteController.text != _initialWebsite) return true;
    if (_demoVideoUrlController.text != _initialDemoVideoUrl) return true;
    if (_available != _initialAvailable) return true;
    if (_published != _initialPublished) return true;
    if (_featuresController.text != _initialFeatures) return true;
    if (_technologiesController.text != _initialTechnologies) return true;
    if (_runGuideWindowsController.text != _initialRunGuideWindows) return true;
    if (_runGuideLinuxController.text != _initialRunGuideLinux) return true;

    if (_archiveBytes != null) return true;
    if (_archive != _initialArchive) return true;

    if (_homeEntry != _initialHomeEntry) {
      final h = _homeEntry;
      final ih = _initialHomeEntry;
      if (h == null || ih == null) return true;
      if (h.isPending || ih.isPending) return true;
      if (h.uploaded?.fileId != ih.uploaded?.fileId) return true;
    }

    if (_previewEntries.length != _initialPreviewEntries.length) return true;
    for (int i = 0; i < _previewEntries.length; i++) {
      final current = _previewEntries[i];
      final initial = _initialPreviewEntries[i];
      if (current.isPending || initial.isPending) return true;
      if (current.uploaded?.fileId != initial.uploaded?.fileId) return true;
    }

    return false;
  }

  Future<bool> _onWillPop() async {
    if (!_isDirty || _forcePop) return true;
    if (_saving || _picking || _pickingCover || _pickingArchive) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please wait while upload or save is in progress.')),
      );
      return false;
    }
    if (_isDialogShowing) return false;

    _isDialogShowing = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('You have unsaved changes. Do you want to discard them and leave?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      return confirmed ?? false;
    } finally {
      _isDialogShowing = false;
    }
  }

  void _safePop() {
    if (GoRouter.maybeOf(context) != null && GoRouter.of(context).canPop()) {
      context.pop();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  void initState() {
    super.initState();
    final editing = widget.editingProject;
    if (editing != null) {
      _titleController.text = editing.title;
      _shortDescriptionController.text = editing.shortDescription;
      _descriptionController.text = editing.description;
      // A legacy document can carry a category that is no longer in the
      // dropdown list; DropdownButtonFormField asserts on an unknown
      // initialValue, so fall back to null (owner must re-pick).
      _category = editing.category;
      _type = editing.projectType;
      _domain = editing.domain;
      _priceController.text = editing.price.toString();
      _websiteController.text = editing.websiteUrl;
      _demoVideoUrlController.text = editing.demoVideo?.url ?? '';
      _available = editing.available;
      _published = editing.published;

      // Archive
      _archive = editing.archive;

      // The model already resolves both the legacy and the explicit cases:
      //   * legacy document  -> cover = images.first, previews = images.skip(1)
      //   * explicit fields  -> cover = homeImage,    previews = previewImages
      //   * explicit empty   -> previews stay empty (never re-filled from images)
      // Using those getters means an old project opens in this form with every
      // image it had, split into the two sections, and nothing is lost on save.
      final cover = editing.coverImage;
      if (cover != null) _homeEntry = _ImageEntry.uploaded(cover);
      _previewEntries.addAll(editing.galleryImages.map(_ImageEntry.uploaded));

      _featuresController.text = editing.features.join(', ');
      _technologiesController.text = editing.technologies.join(', ');
      _runGuideWindowsController.text = editing.runGuideWindows;
      _runGuideLinuxController.text = editing.runGuideLinux;
      _runGuideWindowsChars = editing.runGuideWindows.length;
      _runGuideLinuxChars = editing.runGuideLinux.length;
    } else {
      _category = defaultProjectCategory;
    }

    // Baseline for dirty tracking
    _initialTitle = _titleController.text;
    _initialShortDescription = _shortDescriptionController.text;
    _initialDescription = _descriptionController.text;
    _initialCategory = _category;
    _initialType = _type;
    _initialDomain = _domain;
    _initialPrice = _priceController.text;
    _initialWebsite = _websiteController.text;
    _initialDemoVideoUrl = _demoVideoUrlController.text;
    _initialAvailable = _available;
    _initialPublished = _published;
    _initialArchive = _archive;
    _initialHomeEntry = _homeEntry;
    _initialPreviewEntries = List.of(_previewEntries);
    _initialFeatures = _featuresController.text;
    _initialTechnologies = _technologiesController.text;
    _initialRunGuideWindows = _runGuideWindowsController.text;
    _initialRunGuideLinux = _runGuideLinuxController.text;

    // Listen to controller changes so the character counters stay live.
    _runGuideWindowsController.addListener(_onRunGuideChanged);
    _runGuideLinuxController.addListener(_onRunGuideChanged);
  }

  void _onRunGuideChanged() {
    if (!mounted) return;
    setState(() {
      _runGuideWindowsChars = _runGuideWindowsController.text.length;
      _runGuideLinuxChars = _runGuideLinuxController.text.length;
    });
  }

  @override
  void dispose() {
    _runGuideWindowsController.removeListener(_onRunGuideChanged);
    _runGuideLinuxController.removeListener(_onRunGuideChanged);
    _titleController.dispose();
    _shortDescriptionController.dispose();
    _descriptionController.dispose();
    _websiteController.dispose();
    _priceController.dispose();
    _technologiesController.dispose();
    _runGuideWindowsController.dispose();
    _runGuideLinuxController.dispose();
    _demoVideoUrlController.dispose();
    _featuresController.dispose();
    super.dispose();
  }

  String? _validateTitle(String? v) {
    if (v == null || v.trim().isEmpty) return 'Please enter a project title';
    if (v.trim().length > 100) return 'Title must be under 100 characters';
    return null;
  }

  String? _validateShortDescription(String? v) {
    if (v == null || v.trim().isEmpty) {
      return 'Please enter a short description';
    }
    return null;
  }

  String? _validateDescription(String? v) {
    if (v != null && v.trim().length > 5000) {
      return 'Description must be under 5000 characters';
    }
    return null;
  }

  String? _validateWebsite(String? v) {
    if (v == null || v.trim().isEmpty) {
      return 'Please enter a website or demo link';
    }
    final uri = Uri.tryParse(v.trim());
    if (uri == null || uri.host.isEmpty) return 'Please enter a valid URL';
    return null;
  }

  String? _validatePrice(String? v) {
    if (v == null || v.trim().isEmpty) return 'Please enter a price';
    if (int.tryParse(v.trim()) == null) return 'Please enter a valid number';
    return null;
  }

  String? _validateTechnologies(String? v) {
    if (v == null || v.trim().isEmpty) return 'Please enter technologies used';
    if (v.trim().split(',').length > 20) return 'Too many technologies';
    return null;
  }

  String? _validateFeatures(String? v) {
    final items = (v ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (items.length > maxMainFeatures) {
      return 'Too many main features (max $maxMainFeatures)';
    }
    return null;
  }

  /// Soft limit: the field accepts more text (so nothing is lost mid-edit) but
  /// the form refuses to save once either guide exceeds [maxRunGuideChars].
  String? _validateRunGuide(String? v) {
    if (v != null && v.length > maxRunGuideChars) {
      return 'Run guide must be $maxRunGuideChars characters or fewer';
    }
    return null;
  }

  /// Picks ONE image for the cover, replacing any previous selection.
  ///
  /// Replacing is additive on storage: the old pair is detached from Firestore
  /// but its Telegram file is not deleted (there is no delete endpoint).
  Future<void> _pickCoverImage() async {
    setState(() => _pickingCover = true);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;

      final original = await file.readAsBytes();
      final full = await resizeAndCompressAsync(original, kFullImageOptions);
      final thumb = await resizeAndCompressAsync(original, kThumbnailOptions);
      if (!mounted) return;
      setState(() {
        _homeEntry = _ImageEntry.pending(
          full: full,
          thumb: thumb,
          name: file.name,
        );
      });
    } catch (e) {
      debugPrint('Could not process cover image: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not process the image. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pickingCover = false);
    }
  }

  void _removeCoverImage() {
    setState(() => _homeEntry = null);
  }

  /// Retries a failed cover upload in place, outside the save batch.
  Future<void> _retryCoverImage() async {
    final entry = _homeEntry;
    if (entry == null || !entry.isPending) return;

    setState(() => entry.error = null);
    try {
      final uploaded = await _uploadEntry(entry);
      if (!mounted) return;
      setState(() => _homeEntry = _ImageEntry.uploaded(uploaded));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Cover image uploaded')));
    } catch (e) {
      if (!mounted) return;
      setState(() => entry.error = e.toString());
    }
  }

  /// Picks preview images, then resize + compress each one sequentially with a
  /// progress indicator (isolates on mobile, event-loop yields on web).
  Future<void> _pickPreviewImages() async {
    final remaining = maxPreviewImages - _previewEntries.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Maximum of $maxPreviewImages images reached')),
      );
      return;
    }

    final picked = await ImagePicker().pickMultiImage();
    if (picked.isEmpty) return;

    setState(() => _picking = true);
    try {
      for (final file in picked.take(remaining)) {
        final original = await file.readAsBytes();
        final full = await resizeAndCompressAsync(original, kFullImageOptions);
        final thumb = await resizeAndCompressAsync(original, kThumbnailOptions);
        if (!mounted) return;
        setState(() {
          _previewEntries.add(
            _ImageEntry.pending(full: full, thumb: thumb, name: file.name),
          );
        });
      }
      if (mounted && picked.length > remaining) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Only the first images were kept (max $maxPreviewImages)',
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Could not process preview images: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not process the images. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _removePreviewImage(int index) {
    setState(() => _previewEntries.removeAt(index));
  }

  /// Reorders PREVIEWS only. The cover lives outside this list, so a reorder or
  /// a remove can never move or delete it.
  void _reorderPreviewImage(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    setState(() {
      final item = _previewEntries.removeAt(oldIndex);
      _previewEntries.insert(newIndex, item);
    });
  }

  /// Uploads one entry if it is still pending, and returns the stored image.
  ///
  /// An already-uploaded entry is reused verbatim, so re-saving a project
  /// without touching its images costs zero Telegram calls.
  ///
  /// Rethrows on failure so the caller can mark ONLY the failed row and leave
  /// the rest of the form intact for a retry.
  Future<ProjectImage> _uploadEntry(_ImageEntry entry) async {
    if (!entry.isPending) return entry.uploaded!;

    final fullId = await _uploadBytes(entry.full!, entry.name);
    final thumbId = await _uploadBytes(entry.thumb!, entry.name);
    return ProjectImage(
      fileId: fullId,
      thumbFileId: thumbId,
      fileName: entry.name,
      size: entry.full!.length,
    );
  }

  /// Retries a single failed preview by re-uploading it immediately and
  /// swapping the row for the uploaded version.
  Future<void> _retryPreviewImage(int index) async {
    final entry = _previewEntries[index];
    if (!entry.isPending) return;

    setState(() => entry.error = null);
    try {
      final uploaded = await _uploadEntry(entry);
      if (!mounted) return;
      setState(() => _previewEntries[index] = _ImageEntry.uploaded(uploaded));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${entry.name} uploaded')));
    } catch (e) {
      if (!mounted) return;
      setState(() => entry.error = e.toString());
    }
  }

  /// Picks a ZIP file for the project archive (index.zip deliverable).
  Future<void> _pickArchive() async {
    setState(() {
      _pickingArchive = true;
      _archiveError = null;
    });

    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );

      if (files.isEmpty) return;
      final file = files.first;

      // Telegram's sendDocument limit is 50MB
      const maxSize = 52428800;
      final length = file.lengthSync() ?? await file.length();

      if (length == null) {
        throw Exception('Could not determine file size');
      }

      if (length > maxSize) {
        throw Exception(
          'File too large. Maximum size is 50 MB ($length bytes)',
        );
      }

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw Exception('Could not read file data');
      }

      if (!mounted) return;
      setState(() {
        _archiveBytes = bytes;
        // Store pending archive info (not uploaded yet)
        _archive = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Selected: ${file.name} (${_formatBytes(length)})'),
        ),
      );
    } catch (e) {
      debugPrint('Failed to pick archive file: $e');
      if (!mounted) return;
      setState(
        () => _archiveError = 'Could not select the file. Please try again.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not select the file. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _pickingArchive = false);
    }
  }

  void _removeArchive() {
    final price = int.tryParse(_priceController.text.trim()) ?? 0;
    if (price > 0) {
      setState(() {
        _archiveError = 'Cannot remove ZIP while price is greater than 0. Set price to 0 first or attach a replacement ZIP.';
      });
      return;
    }
    setState(() {
      _archive = null;
      _archiveBytes = null;
      _archiveError = null;
    });
  }

  /// Fills both run-guide fields with the standard static-website guide from
  /// [kStandardRunGuideWindows] / [kStandardRunGuideLinux], substituting
  /// [INDEX.ZIP] and [FOLDER] placeholders with the actual archive file name
  /// (or 'index.zip' / 'index' as fallback). Asks for confirmation if either
  /// field already has content.
  void _insertStandardGuide() {
    final archiveName = (_archive?.fileName ?? (_archiveBytes != null ? 'index.zip' : null));
    final folderName = archiveName != null && archiveName.endsWith('.zip')
        ? archiveName.substring(0, archiveName.length - 4)
        : 'index';
    final windowsGuide = kStandardRunGuideWindows
        .replaceAll('[INDEX.ZIP]', archiveName ?? 'index.zip')
        .replaceAll('[FOLDER]', folderName);
    final linuxGuide = kStandardRunGuideLinux
        .replaceAll('[INDEX.ZIP]', archiveName ?? 'index.zip')
        .replaceAll('[FOLDER]', folderName);

    final hasExistingWindows = _runGuideWindowsController.text.trim().isNotEmpty;
    final hasExistingLinux = _runGuideLinuxController.text.trim().isNotEmpty;

    if (hasExistingWindows || hasExistingLinux) {
      showDialog<bool?>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Overwrite existing guides?'),
          content: Text(
            'This will replace ${[if (hasExistingWindows) 'Windows', if (hasExistingLinux) 'Linux'].join(' and ')} steps. Continue?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      ).then<dynamic>((confirmed) {
        if (!mounted || confirmed != true) return;
        setState(() {
          _runGuideWindowsController.text = windowsGuide;
          _runGuideLinuxController.text = linuxGuide;
        });
      });
    } else {
      setState(() {
        _runGuideWindowsController.text = windowsGuide;
        _runGuideLinuxController.text = linuxGuide;
      });
    }
  }

  /// Uploads the archive ZIP to Telegram storage with purpose=archive flag.
  ///
  /// Archives can be up to 50 MB (Telegram's sendDocument limit), so the timeout
  /// is generous: 5 minutes for the full round trip (client → Edge Function →
  /// Telegram → response back). A 20 MB upload on a slow connection can take
  /// 2-3 minutes; the 5-minute ceiling ensures the UI never hangs indefinitely.
  Future<ProjectArchive> _uploadArchive(Uint8List bytes, String name) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('You must be signed in.');

    final token = await user.getIdToken();
    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse('$kFunctionsBaseUrl/telegram-upload'),
          )
          ..headers['Authorization'] = 'Bearer $token'
          ..fields['purpose'] = 'archive'
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: name.endsWith('.zip') ? name : '$name.zip',
              contentType: MediaType('application', 'zip'),
            ),
          );

    final streamed = await request.send().timeout(
      Duration(minutes: 5),
      onTimeout: () {
        throw Exception(
          'Archive upload timed out after 5 minutes. Please check your '
          'internet connection and try again. Large files may take several '
          'minutes to upload.',
        );
      },
    );
    final response = await http.Response.fromStream(streamed);

    if (response.statusCode != 200) {
      throw Exception(
        'Archive upload failed (${response.statusCode}): ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final fileId = data['fileId'] as String;

    return ProjectArchive(
      fileId: fileId,
      fileName: 'index.zip',
      size: bytes.length,
      mime: 'application/zip',
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _buildArchivePicker() {
    final hasArchive = _archive != null || _archiveBytes != null;

    if (!hasArchive) {
      return OutlinedButton.icon(
        onPressed: _pickingArchive ? null : _pickArchive,
        icon: Icon(Icons.folder_zip_outlined),
        label: Text('Select ZIP file (index.zip)'),
      );
    }

    final displayName = _archive?.fileName ?? 'index.zip (pending upload)';
    final displaySize = _archive?.size ?? _archiveBytes!.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                Icons.folder_zip,
                size: 40,
                color: Theme.of(context).colorScheme.primary,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      _formatBytes(displaySize),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (_archive == null && _archiveBytes != null)
                      Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'Will be uploaded on save',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.tertiary,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _removeArchive,
                icon: Icon(Icons.close, size: 20),
                tooltip: 'Remove',
                color: Theme.of(context).colorScheme.error,
              ),
            ],
          ),
        ),
        if (_archiveError != null) ...[
          SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.error_outline,
                size: 16,
                color: Theme.of(context).colorScheme.error,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  _archiveError!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              TextButton(onPressed: _pickArchive, child: Text('Retry')),
            ],
          ),
        ],
      ],
    );
  }

  /// Uploads one compressed blob to the owner-only `telegram-upload`
  /// function with a fresh Firebase ID token per call.
  Future<String> _uploadBytes(Uint8List bytes, String originalName) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('You must be signed in.');

    final mime = encodedMime(bytes);
    final fileName = withMimeExtension(originalName, mime);
    final token = await user.getIdToken();

    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse('$kFunctionsBaseUrl/telegram-upload'),
          )
          ..headers['Authorization'] = 'Bearer $token'
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: fileName,
              // The mime is already known here — it was derived from the bytes. It
              // has to be declared on the part, because `fromBytes` otherwise sends
              // `application/octet-stream` and the function rejected every project
              // image uploaded from a browser with
              // "File type not allowed: application/octet-stream".
              contentType: _mediaTypeOf(mime),
            ),
          );

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) {
      throw Exception(
        'Upload failed (${response.statusCode}): ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return data['fileId'] as String;
  }

  /// The part's Content-Type, or null when the mime is not a well-formed one.
  ///
  /// Null is better than throwing here: the function also accepts an allowed
  /// extension with an unusable mime, so an unexpected value degrades to the
  /// server-side fallback instead of failing the upload outright.
  static MediaType? _mediaTypeOf(String mime) {
    try {
      return MediaType.parse(mime);
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_category == null || _type == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please pick a category and project type')),
      );
      return;
    }
    // The cover is REQUIRED: it is what every project card and the detail hero
    // show. Previews are optional.
    if (_homeEntry == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Please add a home/cover image')));
      return;
    }

    final price = int.tryParse(_priceController.text.trim()) ?? 0;
    final hasArchive = _archive != null || _archiveBytes != null;
    if (price > 0 && !hasArchive) {
      setState(() {
        _archiveError = 'A ZIP deliverable is required for paid projects.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please upload an index.zip file for paid projects')),
      );
      return;
    } else {
      setState(() {
        _archiveError = null;
      });
    }

    setState(() {
      _saving = true;
      _saveStatus = null;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('You must be signed in.');

      // Upload pending images first (2 function calls each: full + thumb).
      // Nothing is written to Firestore until every upload has succeeded.
      //
      // The COVER is uploaded first, then the previews in order, so the saved
      // `images` list comes out as [cover, ...previews] — which is exactly what
      // the legacy readers of `images.first` expect.
      final pendingPreviews = _previewEntries.where((e) => e.isPending).length;

      ProjectImage? cover;
      try {
        if (_homeEntry!.isPending && mounted) {
          setState(() => _saveStatus = 'Uploading cover image...');
        }
        cover = await _uploadEntry(_homeEntry!);
      } catch (e) {
        if (mounted) setState(() => _homeEntry!.error = e.toString());
        rethrow;
      }

      final previews = <ProjectImage>[];
      var done = 0;
      for (final entry in _previewEntries) {
        if (entry.isPending && mounted) {
          setState(
            () => _saveStatus =
                'Uploading preview ${done + 1} of $pendingPreviews...',
          );
        }
        try {
          previews.add(await _uploadEntry(entry));
        } catch (e) {
          // Mark this row only; the rest stay uploaded and the owner can
          // retry just the failed image.
          if (mounted) setState(() => entry.error = e.toString());
          rethrow;
        }
        if (entry.isPending) done++;
      }

      // Non-null: _save() refuses to run without a cover, and the catch above
      // rethrows, so control only reaches here on a successful upload.
      final homeImage = cover;
      final previewImages = List<ProjectImage>.unmodifiable(previews);
      // Legacy mirror: cover first, then the previews. Kept in sync on purpose
      // so the three card widgets and the chat/inbox thumbnail keep working.
      // The composition lives on the model so the invariant is testable.
      final images = Project.legacyImageMirror(homeImage, previewImages);

      // Upload archive if new bytes are pending
      ProjectArchive? finalArchive = _archive;
      if (_archiveBytes != null && mounted) {
        setState(() => _saveStatus = 'Uploading project archive...');
        try {
          finalArchive = await _uploadArchive(_archiveBytes!, 'index.zip');
        } catch (e) {
          if (mounted) setState(() => _archiveError = e.toString());
          rethrow;
        }
      }

      if (mounted) setState(() => _saveStatus = 'Saving project…');

      final project = Project(
        id: widget.editingProject?.id ?? '',
        title: _titleController.text.trim(),
        shortDescription: _shortDescriptionController.text.trim(),
        description: _descriptionController.text.trim(),
        category: _category!,
        projectType: _type!,
        domain: _domain,
        price: int.parse(_priceController.text.trim()),
        websiteUrl: _websiteController.text.trim(),
        features: _featuresController.text
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .fold(<String>[], (list, item) {
              if (!list.any((e) => e.toLowerCase() == item.toLowerCase())) {
                list.add(item);
              }
              return list;
            }),
        technologies: _technologiesController.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        images: images,
        homeImage: homeImage,
        archive: finalArchive,
        previewImages: previewImages,
        // The document now always carries an explicit preview list, so an empty
        // one must stay empty on re-read instead of being refilled from images.
        hasExplicitPreviews: true,
        demoVideo: _demoVideoUrlController.text.trim().isEmpty
            ? null
            : ProjectDemoVideo(url: _demoVideoUrlController.text.trim()),
        available: _available,
        published: _published,
        isOwner: true,
        createdBy: user.uid,
        createdAt: widget.editingProject?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
        runGuideWindows: _runGuideWindowsController.text.trim(),
        runGuideLinux: _runGuideLinuxController.text.trim(),
      );

      final repo = ref.read(projectRepositoryProvider);
      if (widget.editingProject != null) {
        await repo.updateProject(project);
      } else {
        await repo.createProject(project);
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Project saved')));
        setState(() {
          _forcePop = true;
        });
        _safePop();
      }
    } catch (e) {
      debugPrint('Failed to save project: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not save the project. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveStatus = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authAsync = ref.watch(authStateProvider);
    if (authAsync.isLoading || !authAsync.hasValue) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.editingProject == null ? 'Upload Project' : 'Edit Project',
          ),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final isOwner = ref.watch(ownerStatusProvider);
    if (!isOwner) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Access denied. Only project owners can upload or edit projects.'),
            ),
          );
          _safePop();
        }
      });
      return Scaffold(
        appBar: AppBar(
          title: const Text('Access Denied'),
        ),
        body: const Center(
          child: Text('Redirecting...'),
        ),
      );
    }

    return PopScope(
      canPop: !_isDirty || _saving || _forcePop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && mounted) {
          setState(() {
            _forcePop = true;
          });
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.editingProject == null ? 'Upload Project' : 'Edit Project',
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: (_saving || _picking || _pickingCover || _pickingArchive)
                ? null
                : () async {
                    if (!_isDirty) {
                      _safePop();
                      return;
                    }
                    final shouldPop = await _onWillPop();
                    if (shouldPop && mounted) {
                      setState(() {
                        _forcePop = true;
                      });
                      _safePop();
                    }
                  },
          ),
        ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _TextFieldRow(
                  label: 'Project Title *',
                  controller: _titleController,
                  validator: _validateTitle,
                  maxLines: 1,
                ),
                SizedBox(height: 16),
                _TextFieldRow(
                  label: 'Short Description *',
                  controller: _shortDescriptionController,
                  validator: _validateShortDescription,
                  minLines: 2,
                  maxLines: null,
                ),
                SizedBox(height: 16),
                _TextFieldRow(
                  label: 'Full Description',
                  controller: _descriptionController,
                  validator: _validateDescription,
                  maxLines: 6,
                ),
                SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: InputDecoration(
                    labelText: 'Project Category *',
                    border: OutlineInputBorder(),
                  ),
                  items:
                      [
                        ...projectCategories,
                        if (widget.editingProject != null &&
                            !projectCategories.contains(
                              widget.editingProject!.category,
                            ))
                          widget.editingProject!.category,
                      ].map((c) {
                        // The item's VALUE is the stored category; only the text
                        // shown to the owner uses the friendly label.
                        return DropdownMenuItem(
                          value: c,
                          child: Text(projectCategoryLabel(c)),
                        );
                      }).toList(),
                  onChanged: (v) => setState(() => _category = v),
                ),
                if (_category == 'Template') ...[
                  SizedBox(height: 6),
                  Text(
                    kTemplateCategoryHelper,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
                SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: InputDecoration(
                    labelText: 'Project Type *',
                    border: OutlineInputBorder(),
                  ),
                  items: projectTypes.map((t) {
                    return DropdownMenuItem(value: t, child: Text(t));
                  }).toList(),
                  onChanged: (v) => setState(() => _type = v),
                ),
                SizedBox(height: 16),
                // Domain is REQUIRED for new uploads; legacy edits fall back to the stored value (or 'Other')
                // so old documents never block saving. DropdownButtonFormField asserts on an unknown
                // initialValue, which is why the containment guard below exists.
                DropdownButtonFormField<String>(
                  initialValue: widget.editingProject != null
                      ? (projectDomains.contains(_domain) ? _domain : defaultProjectDomain)
                      : null,
                  decoration: InputDecoration(
                    labelText: 'Domain *',
                    border: OutlineInputBorder(),
                    hintText: 'Select a domain',
                  ),
                  items: projectDomains.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                  validator: (v) {
                    if (widget.editingProject != null) return null;
                    if (v == null || v.isEmpty) return 'Please select a domain';
                    return null;
                  },
                  onChanged: (v) => setState(() => _domain = v ?? defaultProjectDomain),
                ),
                SizedBox(height: 16),
                TextFormField(
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Price (₹) *',
                    border: OutlineInputBorder(),
                  ),
                  controller: _priceController,
                  validator: _validatePrice,
                ),
                SizedBox(height: 16),
                _TextFieldRow(
                  label: 'Website / Demo Link *',
                  controller: _websiteController,
                  validator: _validateWebsite,
                  maxLines: 1,
                ),
                SizedBox(height: 16),
                _TextFieldRow(
                  label: 'Demo Video (link, optional)',
                  controller: _demoVideoUrlController,
                  hint: 'e.g. https://youtu.be/...',
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final uri = Uri.tryParse(v.trim());
                    if (uri == null || uri.host.isEmpty) {
                      return 'Please enter a valid URL';
                    }
                    return null;
                  },
                  maxLines: 1,
                ),
                SizedBox(height: 16),
                Builder(
                  builder: (context) {
                    final scheme = Theme.of(context).colorScheme;
                    return Row(
                      children: [
                        Expanded(
                          child: FilterChip(
                            label: Text(
                              _available ? 'Available' : 'Unavailable',
                            ),
                            selected: _available,
                            onSelected: (sel) =>
                                setState(() => _available = sel),
                            selectedColor: scheme.primary,
                            checkmarkColor: scheme.onPrimary,
                            labelStyle: TextStyle(
                              color: _available
                                  ? scheme.onPrimary
                                  : scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilterChip(
                            label: Text(_published ? 'Published' : 'Draft'),
                            selected: _published,
                            onSelected: (sel) =>
                                setState(() => _published = sel),
                            selectedColor: scheme.primary,
                            checkmarkColor: scheme.onPrimary,
                            labelStyle: TextStyle(
                              color: _published
                                  ? scheme.onPrimary
                                  : scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                SizedBox(height: 16),
                _SectionTitle(title: 'Home / Cover Image *'),
                SizedBox(height: 8),
                Text(
                  'Shown on the project card and at the top of the project '
                  'page. One image.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 8),
                _CoverPicker(
                  entry: _homeEntry,
                  picking: _pickingCover,
                  onPick: _pickCoverImage,
                  onRemove: _removeCoverImage,
                  onRetry: _retryCoverImage,
                ),
                SizedBox(height: 20),
                _SectionTitle(title: 'Preview Images / Screenshots'),
                SizedBox(height: 8),
                Text(
                  'Extra screenshots shown in the project gallery. Multiple '
                  'select, reorder, remove. Optional.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 8),
                ImagePreviewList(
                  entries: _previewEntries
                      .map(
                        (e) => ImagePreviewEntry(
                          preview: e.isPending ? e.thumb : null,
                          label: e.name,
                          error: e.error,
                        ),
                      )
                      .toList(),
                  onRemove: _removePreviewImage,
                  onReorder: _reorderPreviewImage,
                  onAdd: _pickPreviewImages,
                  onRetry: _retryPreviewImage,
                  maxImages: maxPreviewImages,
                  adding: _picking,
                ),
                SizedBox(height: 20),
                _SectionTitle(title: 'Project Archive (ZIP Deliverable)'),
                SizedBox(height: 8),
                Text(
                  'Upload the index.zip file that students will receive after '
                  'payment. Required for purchasable projects.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 8),
                _buildArchivePicker(),
                SizedBox(height: 16),
                _SectionTitle(title: 'Main Features'),
                SizedBox(height: 8),
                _CommaFeaturesField(
                  controller: _featuresController,
                  validator: _validateFeatures,
                  commaFeaturesCount: widget.editingProject?.features.where((f) => f.contains(',')).length ?? 0,
                ),
                SizedBox(height: 16),
                _SectionTitle(
                  title: 'Technologies Used (comma separated or chips)',
                ),
                SizedBox(height: 8),
                _TextFieldRow(
                  label: 'Technologies *',
                  controller: _technologiesController,
                  hint: 'e.g. Flutter, Firebase, Dart',
                  maxLines: 3,
                  validator: _validateTechnologies,
                ),
                SizedBox(height: 24),
                _SectionTitle(title: 'How to run this project'),
                SizedBox(height: 6),
                Text(
                  'Optional: step-by-step instructions for students to run your project.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 4),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _insertStandardGuide(),
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: const Text('Insert static website guide'),
                    ),
                  ],
                ),
                SizedBox(height: 4),
                Text(
                  'Only for HTML/CSS/JS projects. Write your own steps for '
                  'PHP, Flutter or other stacks.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontStyle: FontStyle.italic,
                  ),
                ),
                SizedBox(height: 12),
                _TextFieldRow(
                  key: const Key('runGuideWindowsField'),
                  label: 'Windows steps',
                  controller: _runGuideWindowsController,
                  minLines: 4,
                  maxLines: 14,
                  hint: 'Step 1 – Extract ZIP Folder ...',
                  maxLength: maxRunGuideChars,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  helperText: kRunGuideStepFormatHelper,
                  validator: _validateRunGuide,
                ),
                SizedBox(height: 4),
                Text(
                  '$_runGuideWindowsChars / $maxRunGuideChars characters',
                  style: TextStyle(
                    fontSize: 11,
                    color: _runGuideWindowsChars > maxRunGuideChars
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 12),
                _TextFieldRow(
                  key: const Key('runGuideLinuxField'),
                  label: 'Ubuntu / Linux steps',
                  controller: _runGuideLinuxController,
                  minLines: 4,
                  maxLines: 14,
                  hint: 'Step 1 - Extract ZIP Folder ...',
                  maxLength: maxRunGuideChars,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  helperText: kRunGuideStepFormatHelper,
                  validator: _validateRunGuide,
                ),
                SizedBox(height: 4),
                Text(
                  '$_runGuideLinuxChars / $maxRunGuideChars characters',
                  style: TextStyle(
                    fontSize: 11,
                    color: _runGuideLinuxChars > maxRunGuideChars
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Preview'),
                  subtitle: const Text(
                    'Show the guide exactly as students will see it.',
                  ),
                  value: _showRunGuidePreview,
                  onChanged: (value) =>
                      setState(() => _showRunGuidePreview = value),
                ),
                if (_showRunGuidePreview)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        _runGuideWindowsController,
                        _runGuideLinuxController,
                      ]),
                      builder: (context, _) => RunGuideSection(
                        runGuideWindows: _runGuideWindowsController.text,
                        runGuideLinux: _runGuideLinuxController.text,
                      ),
                    ),
                  ),
                SizedBox(height: 16),
                if (_saveStatus != null) ...[
                  Text(_saveStatus!),
                  SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        onPressed: _saving ? null : _save,
                        loading: _saving,
                        child: Text(
                          widget.editingProject == null
                              ? 'Save Project'
                              : 'Update Project',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
}

/// Single-slot picker for the project's cover image.
///
/// Mirrors `ImagePreviewList`'s look and behaviour (thumbnail, replace,
/// remove, per-row retry) but for exactly one image, using the same
/// [_ImageEntry] state so the pending/uploaded/failed lifecycle is identical.
class _CoverPicker extends StatelessWidget {
  final _ImageEntry? entry;
  final bool picking;
  final VoidCallback onPick;
  final VoidCallback onRemove;
  final VoidCallback onRetry;

  const _CoverPicker({
    required this.entry,
    required this.picking,
    required this.onPick,
    required this.onRemove,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final current = entry;
    if (current == null) {
      return OutlinedButton.icon(
        onPressed: picking ? null : onPick,
        icon: Icon(Icons.add_photo_alternate_outlined),
        label: Text('Select cover image'),
      );
    }

    final error = current.error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 96,
                height: 96,
                child: current.isPending
                    // Not uploaded yet: show the locally compressed thumbnail.
                    ? Image.memory(current.thumb!, fit: BoxFit.cover)
                    : ProjectImageWidget(
                        image: current.uploaded!,
                        isThumbnail: true,
                      ),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    current.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 8),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: picking ? null : onPick,
                        icon: Icon(Icons.swap_horiz, size: 18),
                        label: Text('Replace'),
                      ),
                      SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: onRemove,
                        icon: Icon(Icons.delete_outline, size: 18),
                        label: Text('Remove'),
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        // A failed upload shows the reason and a retry, exactly like a failed
        // row in ImagePreviewList.
        if (error != null) ...[
          SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.error_outline,
                size: 16,
                color: Theme.of(context).colorScheme.error,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  error,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              TextButton(onPressed: onRetry, child: Text('Retry')),
            ],
          ),
        ],
      ],
    );
  }
}

class _TextFieldRow extends StatelessWidget {
  final String label;
  final String? hint;
  final String? helperText;
  final TextEditingController? controller;
  final String? Function(String?)? validator;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final MaxLengthEnforcement? maxLengthEnforcement;

  const _TextFieldRow({
    super.key,
    required this.label,
    this.hint,
    this.helperText,
    this.controller,
    this.validator,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.maxLengthEnforcement,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          validator: validator,
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          maxLengthEnforcement: maxLengthEnforcement,
          decoration: InputDecoration(
            hintText: hint ?? 'e.g. ...',
            helperText: helperText,
            helperMaxLines: 3,
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
    );
  }
}

class _CommaFeaturesField extends StatefulWidget {
  final TextEditingController controller;
  final FormFieldValidator<String>? validator;
  final int commaFeaturesCount;

  const _CommaFeaturesField({
    required this.controller,
    this.validator,
    required this.commaFeaturesCount,
  });

  @override
  State<_CommaFeaturesField> createState() => _CommaFeaturesFieldState();
}

class _CommaFeaturesFieldState extends State<_CommaFeaturesField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    setState(() {});
  }

  List<String> get _parsed {
    return widget.controller.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .fold(<String>[], (list, item) {
          if (!list.any((e) => e.toLowerCase() == item.toLowerCase())) {
            list.add(item);
          }
          return list;
        });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final parsed = _parsed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: widget.controller,
          decoration: InputDecoration(
            labelText: 'Main Features (separate with commas) *',
            hintText: 'e.g. Login, Payments, Admin panel',
            border: OutlineInputBorder(),
          ),
          maxLines: 3,
          validator: widget.validator,
        ),
        if (widget.commaFeaturesCount > 0) ...[
          SizedBox(height: 4),
          Text(
            '${widget.commaFeaturesCount} feature(s) contain commas and will become separate boxes',
            style: TextStyle(fontSize: 12, color: scheme.primary, fontStyle: FontStyle.italic),
          ),
        ],
        if (parsed.isNotEmpty) ...[
          SizedBox(height: 8),
          Text(
            'Preview (${parsed.length}):',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: scheme.onSurfaceVariant),
          ),
          SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: parsed.map((item) {
              return Chip(
                label: Text(item),
                backgroundColor: scheme.surfaceContainerHigh,
                shape: const StadiumBorder(),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
