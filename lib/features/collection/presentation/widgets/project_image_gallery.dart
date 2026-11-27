import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../models/project_image.dart';
import 'project_image_widget.dart';

/// An inline, synchronised 5-image swipe gallery.
///
/// Shows the current preview (with PageView) and a horizontal thumbnail strip.
/// Tapping a thumbnail jumps to that page; swiping the preview updates the
/// selected thumbnail and keeps it visible. Tapping the main preview opens the
/// full-screen viewer at the selected index.
class ProjectImageGallery extends StatefulWidget {
  final List<ProjectImage> images;

  /// Drives gradient placeholders when images fail to load.
  final String category;

  /// Project id used for public image proxy authorization.
  final String? projectId;

  /// Opens the preview at [index] in the full-screen viewer.
  final ValueChanged<int> onOpen;

  static const double _thumbSize = 92;
  static const double _corner = 12;

  ProjectImageGallery({
    super.key,
    required this.images,
    required this.onOpen,
    this.category = 'Other',
    this.projectId,
  });

  @override
  State<ProjectImageGallery> createState() => _ProjectImageGalleryState();
}

class _ProjectImageGalleryState extends State<ProjectImageGallery> {
  late PageController _pageController;
  late ScrollController _thumbController;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _thumbController = ScrollController();
    _index = 0;
  }

  @override
  void didUpdateWidget(ProjectImageGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    final imagesChanged = oldWidget.images.length != widget.images.length ||
        _fileIds(oldWidget.images) != _fileIds(widget.images);
    if (!imagesChanged) return;

    if (widget.images.isEmpty) {
      _index = 0;
      return;
    }

    if (_index >= widget.images.length) {
      _index = widget.images.length - 1;
    }

    if (_pageController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pageController.hasClients) return;
        _pageController.jumpToPage(_index);
      });
    }

    _ensureThumbVisible(_index);
  }

  List<String> _fileIds(List<ProjectImage> imgs) {
    return imgs
        .map((i) => '${i.fileId}|${i.thumbFileId}|${i.isUsable}')
        .toList(growable: false);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _thumbController.dispose();
    super.dispose();
  }

  void _onPageChanged(int page) {
    if (!mounted) return;
    setState(() {
      _index = page;
    });
    _ensureThumbVisible(page);
  }

  void _select(int index) {
    if (index < 0 || index >= widget.images.length) return;
    setState(() {
      _index = index;
    });
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: Duration(milliseconds: 220),
        curve: Curves.easeInOut,
      );
    }
    _ensureThumbVisible(index);
  }

  void _ensureThumbVisible(int index) {
    if (!_thumbController.hasClients) return;
    const size = ProjectImageGallery._thumbSize;
    const gap = 10.0;
    final viewport = _thumbController.position.viewportDimension;
    final target = (size + gap) * index - (viewport / 2 - size / 2);
    final max = _thumbController.position.maxScrollExtent;
    final min = 0.0;
    final offset = target.clamp(min, max);
    if (_thumbController.offset == offset) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_thumbController.hasClients) return;
      _thumbController.animateTo(
        offset,
        duration: Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    if (images.isEmpty) return SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Preview Images',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            Spacer(),
            _CountChip(count: images.length),
          ],
        ),
        SizedBox(height: 10),
        AspectRatio(
          aspectRatio: 16 / 10,
          child: ClipRRect(
            key: ValueKey('project_gallery_pager_container'),
            borderRadius: BorderRadius.circular(ProjectImageGallery._corner),
            child: PageView.builder(
              key: ValueKey('project_gallery_pager'),
              controller: _pageController,
              itemCount: images.length,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, index) {
                final image = images[index];
                return GestureDetector(
                  onTap: () => widget.onOpen(index),
                  child: ProjectProgressiveImage(
                    key: ValueKey('gallery_page_$index'),
                    image: image,
                    category: widget.category,
                    fit: BoxFit.cover,
                    projectId: widget.projectId,
                  ),
                );
              },
            ),
          ),
        ),
        if (images.length > 1) ...[
          SizedBox(height: 10),
          SizedBox(
            height: ProjectImageGallery._thumbSize,
            child: ListView.separated(
              controller: _thumbController,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.zero,
              itemCount: images.length,
              separatorBuilder: (_, _) => SizedBox(width: 10),
              itemBuilder: (context, index) {
                final image = images[index];
                final selected = index == _index;
                return _Thumb(
                  key: ValueKey('gallery_thumb_$index'),
                  index: index,
                  image: image,
                  category: widget.category,
                  projectId: widget.projectId,
                  selected: selected,
                  onTap: () => _select(index),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  final int index;
  final ProjectImage image;
  final String category;
  final String? projectId;
  final bool selected;
  final VoidCallback onTap;

  const _Thumb({
    super.key,
    required this.index,
    required this.image,
    required this.category,
    this.projectId,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(ProjectImageGallery._corner),
            child: SizedBox(
              width: ProjectImageGallery._thumbSize,
              height: ProjectImageGallery._thumbSize,
              child: ProjectImageWidget(
                key: ValueKey('gallery_thumb_widget_$index'),
                image: image,
                isThumbnail: true,
                category: category,
                projectId: projectId,
              ),
            ),
          ),
          if (selected)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(ProjectImageGallery._corner),
                  border: Border.all(color: AppTheme.primary, width: 2.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final int count;

  const _CountChip({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$count ${count == 1 ? 'photo' : 'photos'}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppTheme.primary,
        ),
      ),
    );
  }
}
