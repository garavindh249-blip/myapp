import 'package:flutter/material.dart';

import '../../models/chat_summary.dart';
import '../../utils/chat_time.dart';

/// The request card that travels inside a chat bubble.
///
/// Shows title, college, final submission date and a static "Request sent"
/// label. It deliberately does NOT show the request status: the value in
/// Firestore changes over time, and a status frozen inside a chat message
/// would be permanently misleading. My Requests is the live view.
class RequestCardBubble extends StatelessWidget {
  final ChatRequestRef request;
  final bool onLightBackground;

  RequestCardBubble({
    super.key,
    required this.request,
    required this.onLightBackground,
  });

  @override
  Widget build(BuildContext context) {
    // The card is a light "paper" surface in both themes, so its text uses
    // fixed dark tones for >=4.5:1 contrast instead of theme colors that flip
    // to near-white in dark mode.
    const muted = Color(0xFF4B5563);
    const accent = Color(0xFF4338CA);

    return SizedBox(
      width: 260,
      child: Container(
        padding: EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: onLightBackground ? Color(0xFFF8F8FB) : Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'Request sent',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ),
            SizedBox(height: 10),
            Text(
              request.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF111827),
              ),
            ),
            if (request.college.isNotEmpty) ...[
              SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.school_outlined, size: 14, color: muted),
                  SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      request.college,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.calendar_today_outlined, size: 14, color: muted),
                SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Due ${ChatTime.fullDate(request.finalSubmissionDate.toDate())}',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
