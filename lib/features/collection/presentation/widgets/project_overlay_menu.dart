import 'package:flutter/material.dart';

class ProjectOverlayMenu extends StatelessWidget {
  final String projectId;

  ProjectOverlayMenu({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert),
      onSelected: (value) {
        if (value == 'delete') {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('Delete project?'),
              content: Text(
                'This will remove the project from the collection permanently.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text('Delete'),
                ),
              ],
            ),
          );
        } else if (value == 'unpublish') {
          // Real publish/unpublish handled by the repository / form.
        } else if (value == 'publish') {
          // Real publish/unpublish handled by the repository / form.
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(value: 'edit', child: Text('Edit')),
        PopupMenuItem(value: 'publish', child: Text('Publish')),
        PopupMenuItem(value: 'unpublish', child: Text('Unpublish')),
        PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
  }
}
