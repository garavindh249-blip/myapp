import 'package:flutter/material.dart';

/// Newest first / Nearest deadline first.
///
/// Both sorts happen client-side, so neither needs a Firestore index.
class RequestSortToggle extends StatelessWidget {
  final bool byDeadline;
  final ValueChanged<bool> onChanged;

  RequestSortToggle({
    super.key,
    required this.byDeadline,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sort',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => onChanged(false),
                  icon: Icon(Icons.schedule, size: 16),
                  label: Text('Newest'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: !byDeadline
                        ? scheme.primary.withValues(alpha: 0.12)
                        : null,
                    foregroundColor: !byDeadline
                        ? scheme.primary
                        : scheme.onSurface,
                    side: BorderSide(
                      color: !byDeadline ? scheme.primary : scheme.outlineVariant,
                    ),
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  ),
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => onChanged(true),
                  icon: Icon(Icons.event_outlined, size: 16),
                  label: Text('Deadline'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: byDeadline
                        ? scheme.primary.withValues(alpha: 0.12)
                        : null,
                    foregroundColor: byDeadline
                        ? scheme.primary
                        : scheme.onSurface,
                    side: BorderSide(
                      color: byDeadline ? scheme.primary : scheme.outlineVariant,
                    ),
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
