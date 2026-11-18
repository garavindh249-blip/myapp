import 'package:flutter/material.dart';

import '../../../../constants/project_constants.dart';

/// Horizontal category filter.
///
/// Deliberately NOT scrollable on its own: its callers wrap it in a scroll view
/// (the collection header does), and nesting two horizontal scroll views made
/// the row fight the page for drags and clipped the last chip.
class AppCategoryChips extends StatelessWidget {
  final String? selected;
  final ValueChanged<String?>? onSelected;
  final bool showAll;

  AppCategoryChips({
    super.key,
    this.selected,
    this.onSelected,
    this.showAll = true,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showAll) ...[
          _Chip(
            label: 'All',
            selected: selected == null,
            onSelected: () => onSelected?.call(null),
          ),
          SizedBox(width: 8),
        ] else ...[
          SizedBox(width: 8),
        ],
        // The LABEL is the student-facing name; the VALUE passed to
        // `onSelected` and compared against `selected` is the stored category,
        // which is unchanged, so existing projects keep matching.
        ...projectCategories.map((category) {
          return Padding(
            padding: EdgeInsets.only(right: 8),
            child: _Chip(
              label: projectCategoryLabel(category),
              selected: selected == category,
              onSelected: () => onSelected?.call(category),
            ),
          );
        }),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onSelected;

  const _Chip({required this.label, required this.selected, this.onSelected});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilterChip(
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.visible,
      ),
      selected: selected,
      onSelected: (isSelected) {
        if (isSelected) onSelected?.call();
      },
      selectedColor: scheme.primary,
      checkmarkColor: scheme.onPrimary,
      backgroundColor: scheme.surface,
      side: BorderSide(
        color: selected ? scheme.primary : scheme.outlineVariant,
      ),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? scheme.onPrimary : scheme.onSurface,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      visualDensity: VisualDensity.standard,
      showCheckmark: selected,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}
