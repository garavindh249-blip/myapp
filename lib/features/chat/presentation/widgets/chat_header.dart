import 'package:flutter/material.dart';

import '../../../notifications/presentation/widgets/notification_bell.dart';
import 'chat_avatar.dart';

/// App-bar header of the chat screen.
///
/// Student side: "Project Support" + "Ask about any project".
/// Owner side: the student's name + their college.
class ChatHeader extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String subtitle;
  final String? photoUrl;
  final String name;
  final VoidCallback? onBack;

  /// Opens the "Shared media and files" page. Null hides the menu entirely.
  final VoidCallback? onOpenSharedMedia;

  /// Optional tab bar for embedding inside a hub (e.g. Messages hub).
  final PreferredSizeWidget? bottom;

  ChatHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.name,
    this.photoUrl,
    this.onBack,
    this.onOpenSharedMedia,
    this.bottom,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      automaticallyImplyLeading: false,
      leading: onBack == null
          ? null
          : IconButton(icon: Icon(Icons.arrow_back), onPressed: onBack),
      titleSpacing: onBack == null ? 16 : 0,
      title: Row(
        children: [
          ChatAvatar(name: name, photoUrl: photoUrl, radius: 18),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
      actions: [
        // Top right of the Messages header, same reusable widget everywhere.
        NotificationBell(),
        if (onOpenSharedMedia != null)
          PopupMenuButton<String>(
            tooltip: 'Chat options',
            icon: Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'shared_media') onOpenSharedMedia!();
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'shared_media',
                child: Row(
                  children: [
                    Icon(Icons.perm_media_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('Shared media and files'),
                  ],
                ),
              ),
            ],
          )
        else
          SizedBox.shrink(),
      ],
      bottom: bottom,
    );
  }
}
