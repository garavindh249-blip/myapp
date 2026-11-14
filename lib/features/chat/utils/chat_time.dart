import 'package:intl/intl.dart';

/// Shared date/time formatting for the chat and the owner inbox.
///
/// Chat times are shown in the viewer's local timezone on purpose: both sides
/// are on their own device and a chat timestamp is a local conversation, not a
/// distributed log.
class ChatTime {
  ChatTime._();

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// "Today" / "Yesterday" / "5 Oct 2026" — the day separator above a group
  /// of messages.
  static String daySeparator(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(date.year, date.month, date.day);
    final diff = today.difference(that).inDays;

    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('d MMM yyyy').format(date);
  }

  /// "2:05 PM"
  static String clock(DateTime date) => DateFormat('h:mm a').format(date);

  /// Inbox row time: "2:05 PM" today, "Yesterday", or "5 Oct".
  static String inboxStamp(DateTime? date) {
    if (date == null) return '';
    final now = DateTime.now();
    if (_sameDay(date, now)) return DateFormat('h:mm a').format(date);

    final yesterday = now.subtract(Duration(days: 1));
    if (_sameDay(date, yesterday)) return 'Yesterday';
    return DateFormat('d MMM').format(date);
  }

  /// "5 Oct 2026" for the request due date shown inside a card.
  static String fullDate(DateTime date) =>
      DateFormat('d MMM yyyy').format(date);
}
