import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// What a notification row is about. Drives the icon and the accent colour.
enum AppNotificationType {
  message(Icons.chat_bubble_outline, Color(0xFF3B82F6)),
  request(Icons.inbox_outlined, Color(0xFF8B5CF6)),
  status(Icons.sync_alt, Color(0xFF0EA5E9)),
  price(Icons.sell_outlined, Color(0xFF10B981)),

  /// Reserved. Payments are not built yet, so nothing is ever emitted for this
  /// type — but the icon, colour and copy already exist for when they are.
  payment(Icons.payments_outlined, Color(0xFFF59E0B));

  const AppNotificationType(this.icon, this.color);

  final IconData icon;
  final Color color;

  static AppNotificationType fromWire(String value) {
    for (final type in AppNotificationType.values) {
      if (type.name == value) return type;
    }
    return AppNotificationType.message;
  }
}

/// One row in the Notification Center.
///
/// The shape mirrors exactly what the notify-push function writes. The client
/// can mark it read and delete it, and can change nothing else — the Firestore
/// rules refuse every other write.
class AppNotification {
  AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.data,
    required this.read,
    required this.count,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final AppNotificationType type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final bool read;

  /// How many unread events this row represents. Grouped chat rows carry more
  /// than one; a one-off event carries exactly 1.
  final int count;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory AppNotification.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    final created =
        (data['createdAt'] as Timestamp?)?.toDate() ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return AppNotification(
      id: snapshot.id,
      type: AppNotificationType.fromWire(data['type'] as String? ?? 'message'),
      title: data['title'] as String? ?? '',
      body: data['body'] as String? ?? '',
      data: Map<String, dynamic>.from(data['data'] as Map? ?? {}),
      read: data['read'] as bool? ?? false,
      count: (data['count'] as num?)?.toInt() ?? 1,
      createdAt: created,
      // `updatedAt` is what drives ordering for a grouped chat row, so a row
      // always sorts by its most recent event rather than its first.
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate() ?? created,
    );
  }

  String? get chatId => data['chatId'] as String?;
  String? get requestId => data['requestId'] as String?;

  bool get isGrouped => count > 1;
}
