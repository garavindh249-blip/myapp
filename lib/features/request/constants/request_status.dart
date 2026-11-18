import 'package:flutter/material.dart';
import '../models/project_request.dart';

class RequestQuality {
  static bool isNeedsReview(ProjectRequest r) {
    return r.title.trim().length < 4 ||
        r.description.trim().length < 15 ||
        r.studentName.trim().length < 2;
  }
}

/// The six statuses a project request can hold.
///
/// Defined once so the owner inbox, the detail page and the student's My
/// Requests list can never disagree about a name or a colour. The Firestore
/// rules allow exactly these six values.
class RequestStatus {
  RequestStatus._();

  static const String newRequest = 'New';
  static const String discussing = 'Discussing';
  static const String accepted = 'Accepted';
  static const String inProgress = 'In progress';
  static const String delivered = 'Delivered';
  static const String cancelled = 'Cancelled';

  /// In display order.
  static const List<String> all = [
    newRequest,
    discussing,
    accepted,
    inProgress,
    delivered,
    cancelled,
  ];

  /// "New" first in the filter row, because that is what an owner triages.
  static const List<String> filterOrder = [
    newRequest,
    discussing,
    accepted,
    inProgress,
    delivered,
    cancelled,
  ];

  static Color colorFor(String status) {
    switch (status) {
      case newRequest:
        return Color(0xFF4F46E5); // indigo
      case discussing:
        return Color(0xFFF59E0B); // amber
      case accepted:
        return Color(0xFF10B981); // emerald
      case inProgress:
        return Color(0xFF3B82F6); // blue
      case delivered:
        return Color(0xFF6366F1); // indigo, muted
      case cancelled:
        return Color(0xFF6B7280); // grey
      default:
        return Color(0xFF6B7280);
    }
  }

  /// Short helper for the inbox subtitle.
  static bool isFinished(String status) =>
      status == delivered || status == cancelled;
}

/// The colour-coded status pill, shared by the owner inbox, the owner detail
/// page and the student's My Requests list so all three look identical.
class RequestStatusChip extends StatelessWidget {
  final String status;

  /// Compact variant for the dense inbox rows.
  final bool compact;

  RequestStatusChip({
    super.key,
    required this.status,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = RequestStatus.colorFor(status);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: compact ? 11 : 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
