import 'package:flutter/material.dart';

/// One option in a [HubTabBar].
class HubTabItem {
  const HubTabItem({required this.label, this.badgeCount = 0});

  final String label;

  /// Unread / needs-action count shown as a badge. Zero hides the badge.
  final int badgeCount;
}

/// A full-width segmented control used at the top of every bottom-nav hub.
///
/// Equal-width segments inside a rounded track (radius 14, surfaceContainer).
/// Selected segment fills with primary/onPrimary; unselected uses
/// surfaceContainer/onSurfaceVariant. Always 48dp tall tap targets.
/// Scrolls horizontally when labels do not fit (text scale 2.0 on narrow screens).
class HubTabBar extends StatelessWidget implements PreferredSizeWidget {
  const HubTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<HubTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const double height = 48;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _HubSegment(
                item: items[i],
                index: i,
                selected: i == selectedIndex,
                onTap: () => onSelected(i),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HubSegment extends StatelessWidget {
  const _HubSegment({
    required this.item,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final HubTabItem item;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = selected ? scheme.primary : scheme.surfaceContainer;
    final fg = selected ? scheme.onPrimary : scheme.onSurfaceVariant;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Semantics(
              button: true,
              selected: selected,
              label: item.label,
              value: item.badgeCount > 0 ? '${item.badgeCount} unread' : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.badgeCount > 0) ...[
                    _HubBadge(count: item.badgeCount, color: scheme.error),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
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

/// A compact count pill. Kept local so the badge colour always comes from the
/// theme instead of a hard-coded red.
class _HubBadge extends StatelessWidget {
  const _HubBadge({required this.count, required this.color});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Color(0xFFFFFFFF),
        ),
      ),
    );
  }
}
