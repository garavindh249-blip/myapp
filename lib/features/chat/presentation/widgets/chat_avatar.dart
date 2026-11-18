import 'package:flutter/material.dart';


/// Circular avatar that falls back to initials when there is no photo.
/// Used by the chat header, the incoming-bubble avatar and the owner inbox.
class ChatAvatar extends StatelessWidget {
  final String? photoUrl;
  final String name;
  final double radius;

  ChatAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.radius = 20,
  });

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.elementAt(1)[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoUrl != null && photoUrl!.trim().isNotEmpty;
    final trimmed = name.trim();
    final showPerson = !hasPhoto && (trimmed.isEmpty || trimmed.length == 1);

    return CircleAvatar(
      radius: radius,
      backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
      backgroundImage: hasPhoto ? NetworkImage(photoUrl!) : null,
      child: hasPhoto
          ? null
          : showPerson
              ? Icon(Icons.person, size: radius * 1.1, color: Theme.of(context).colorScheme.primary)
              : Text(
                  _initials,
                  style: TextStyle(
                    fontSize: radius * 0.8,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
    );
  }
}
