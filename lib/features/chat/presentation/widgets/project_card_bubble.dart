import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../features/collection/models/project_image.dart';
import '../../../../features/collection/presentation/widgets/project_image_widget.dart';
import '../../models/chat_summary.dart';

/// The project card that travels inside a chat bubble.
///
/// Tapping anywhere on the card opens the real Project Detail page; the card
/// only carries a reference plus a thumbnail, so tapping always re-reads the
/// live project from Firestore.
class ProjectCardBubble extends StatelessWidget {
  final ChatProjectRef project;
  final bool onLightBackground;

  ProjectCardBubble({
    super.key,
    required this.project,
    required this.onLightBackground,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 260,
      child: InkWell(
        onTap: project.id.isEmpty
            ? null
            : () => context.push('/project/${project.id}'),
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: BoxDecoration(
            color: onLightBackground ? Color(0xFFF8F8FB) : Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          padding: EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: ProjectImageWidget(
                    // Reuses the shared in-memory LRU cache used by the grid.
                    image: ProjectImage(
                      fileId: project.thumbFileId,
                      thumbFileId: project.thumbFileId,
                      fileName: '',
                      size: 0,
                    ),
                    isThumbnail: true,
                    projectId: project.id,
                  ),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      project.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        // The card is a light "paper" surface in both themes,
                        // so its text is fixed dark for >=4.5:1 contrast.
                        color: const Color(0xFF111827),
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Price when asked: ₹${project.price}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF4338CA),
                      ),
                    ),
                    SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          'View project',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF4338CA),
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          Icons.arrow_forward,
                          size: 12,
                          color: const Color(0xFF4338CA),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
