import 'package:flutter/material.dart';

import '../../models/chat_summary.dart';
import '../../utils/chat_time.dart';

/// Owner-only strip pinned under the chat header: who the student is, and
/// which project or request they last asked about.
class OwnerStudentBanner extends StatelessWidget {
  final ChatSummary chat;

  /// Newest card message in the conversation, used for the "asked about" line.
  final ChatProjectRef? lastProject;
  final ChatRequestRef? lastRequest;

  OwnerStudentBanner({
    super.key,
    required this.chat,
    this.lastProject,
    this.lastRequest,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.06),
      padding: EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chat.studentName.isEmpty ? 'Student' : chat.studentName,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          SizedBox(height: 2),
          Text(
            [
              if (chat.college.isNotEmpty) chat.college,
              if (chat.department.isNotEmpty) chat.department,
            ].join(' · '),
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (lastRequest != null) ...[
            SizedBox(height: 8),
            _Line(
              icon: Icons.assignment_outlined,
              label: 'Request: ${lastRequest!.title}',
              detail:
                  'Due ${ChatTime.fullDate(lastRequest!.finalSubmissionDate.toDate())}',
            ),
          ] else if (lastProject != null) ...[
            SizedBox(height: 8),
            _Line(
              icon: Icons.collections_bookmark_outlined,
              label: 'Asked about: ${lastProject!.title}',
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? detail;

  const _Line({required this.icon, required this.label, this.detail});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
