import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../constants/request_status.dart';
import '../../models/project_request.dart';

/// One request in the owner's inbox.
///
/// Shows student name and college, the title, a colour-coded status chip, the
/// submission date with a deadline hint, and a dot while the owner has not
/// opened it yet.
class RequestRowCard extends StatelessWidget {
  final ProjectRequest request;
  final VoidCallback? onTap;

  RequestRowCard({super.key, required this.request, this.onTap});

  /// Days until the submission date, measured against local midnight.
  static int daysLeft(Timestamp due) {
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final d = due.toDate();
    final startOfDue = DateTime(d.year, d.month, d.day);
    return startOfDue.difference(startOfToday).inDays;
  }

  /// "5 days left", "Due today", "Overdue by 2 days" — or null when the
  /// request is finished and the deadline no longer matters.
  static ({String text, Color color})? deadlineHint(
    BuildContext context,
    ProjectRequest request,
  ) {
    if (RequestStatus.isFinished(request.status)) return null;

    final days = daysLeft(request.finalSubmissionDate);
    if (days < 0) {
      final n = -days;
      return (
        text: n == 1 ? 'Overdue by 1 day' : 'Overdue by $n days',
        color: Color(0xFFE5484D),
      );
    }
    if (days == 0) {
      return (text: 'Due today', color: Color(0xFFF59E0B));
    }
    if (days == 1) {
      return (text: 'Due tomorrow', color: Color(0xFFF59E0B));
    }
    return (
      text: '$days days left',
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
  }

  @override
  Widget build(BuildContext context) {
    final due = request.finalSubmissionDate.toDate();
    final hint = deadlineHint(context, request);

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      request.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RequestStatusChip(status: request.status, compact: true),
                      if (RequestQuality.isNeedsReview(request)) ...[
                        SizedBox(height: 4),
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.amber.shade700),
                          ),
                          child: Text(
                            'Needs review',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.amber.shade800,
                            ),
                          ),
                        ),
                      ],
                      if (request.isUnseen) ...[
                        SizedBox(height: 4),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              SizedBox(height: 6),
              Text(
                [
                  request.studentName,
                  request.college,
                ].where((s) => s.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  Text(
                    'Due ${DateFormat('d MMM yyyy').format(due)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (hint != null)
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: hint.color.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        hint.text,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: hint.color,
                        ),
                      ),
                    ),
                  if (request.hasQuotedPrice)
                    Text(
                      '₹${request.quotedPrice}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
