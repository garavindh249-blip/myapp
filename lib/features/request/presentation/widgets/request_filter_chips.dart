import 'package:flutter/material.dart';

import '../../constants/request_status.dart';

/// Filter chips for the owner inbox: All plus the six statuses, each with its
/// count taken from the UNFILTERED list.
///
/// Counts come from [counts] rather than from whatever is currently visible, so
/// switching to a status never shows a misleading zero.
class RequestFilterChips extends StatelessWidget {
  /// null means "All".
  final String? selected;

  final Map<String, int> counts;

  final ValueChanged<String?> onChanged;

  RequestFilterChips({
    super.key,
    required this.selected,
    required this.counts,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final total = counts.values.fold<int>(0, (sum, n) => sum + n);

    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 16),
        children: [
          _chip(
            context,
            label: 'All',
            count: total,
            isSelected: selected == null,
            onTap: () => onChanged(null),
          ),
          for (final status in [...RequestStatus.filterOrder, 'Needs review']) ...[
            SizedBox(width: 8),
            _chip(
              context,
              label: status,
              count: counts[status] ?? 0,
              isSelected: selected == status,
              onTap: () => onChanged(status),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(
    BuildContext context, {
    required String label,
    required int count,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: isSelected ? scheme.primary : scheme.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
              SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isSelected
                      ? scheme.onPrimary.withValues(alpha: 0.8)
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
