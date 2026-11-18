import 'dart:typed_data';

import 'package:flutter/material.dart';

/// A single row model for the upload form's image list, so the widget does
/// not need to know about _ImageEntry (which is private to the screen).
class ImagePreviewEntry {
  /// Local thumbnail bytes for a freshly picked image; null once uploaded
  /// (the bytes then live only on the server).
  final Uint8List? preview;

  final String label;

  /// Failure message for this row, if the last upload attempt failed.
  final String? error;

  ImagePreviewEntry({required this.preview, required this.label, this.error});
}

/// Reorderable preview list used by the upload form.
///
/// Supports reorder, remove, add and per-row retry after a failed upload.
class ImagePreviewList extends StatelessWidget {
  final List<ImagePreviewEntry> entries;
  final ValueChanged<int> onRemove;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onAdd;
  final ValueChanged<int>? onRetry;
  final int maxImages;
  final bool adding;

  ImagePreviewList({
    super.key,
    required this.entries,
    required this.onRemove,
    required this.onReorder,
    required this.onAdd,
    this.onRetry,
    this.maxImages = 8,
    this.adding = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (entries.isEmpty)
          Container(
            height: 96,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'No images yet',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: NeverScrollableScrollPhysics(),
            onReorder: onReorder,
            itemCount: entries.length,
            itemBuilder: (context, index) => _ImagePreviewCard(
              key: ValueKey('image_$index'),
              index: index,
              entry: index < entries.length ? entries[index] : null,
              onRemove: () => onRemove(index),
              onRetry: onRetry == null ? null : () => onRetry!(index),
            ),
          ),
        SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: adding || entries.length >= maxImages ? null : onAdd,
          icon: adding
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(Icons.add_photo_alternate_outlined),
          label: Text(
            adding
                ? 'Processing images…'
                : 'Add images (${entries.length}/$maxImages)',
          ),
        ),
      ],
    );
  }
}

class _ImagePreviewCard extends StatelessWidget {
  final int index;
  final ImagePreviewEntry? entry;
  final VoidCallback onRemove;
  final VoidCallback? onRetry;

  const _ImagePreviewCard({
    super.key,
    required this.index,
    required this.entry,
    required this.onRemove,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final preview = entry?.preview;
    final error = entry?.error;

    return Card(
      margin: EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: ListTile(
          leading: SizedBox(
            width: 56,
            height: 56,
            child: preview != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(preview, fit: BoxFit.cover),
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.image_outlined,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
          ),
          title: Text(
            entry?.label ?? 'Image ${index + 1}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: error != null
              ? Text(
                  'Upload failed',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                )
              : Text(
                  index == 0 ? 'Cover image' : 'Image ${index + 1}',
                  style: TextStyle(fontSize: 12),
                ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (index == 0)
                Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.star,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              if (onRetry != null)
                IconButton(
                  icon: Icon(
                    Icons.refresh,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  tooltip: 'Retry upload',
                  onPressed: onRetry,
                ),
              IconButton(
                icon: Icon(
                  Icons.remove_circle_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                onPressed: onRemove,
              ),
              Icon(
                Icons.drag_handle,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
