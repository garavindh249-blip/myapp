import 'package:flutter/material.dart';

import '../../models/project_image.dart';

class ProjectImageWidget extends StatelessWidget {
  final ProjectImage image;
  final bool isThumbnail;
  final ValueChanged<String?>? onImageError;

  ProjectImageWidget({
    super.key,
    required this.image,
    required this.isThumbnail,
    this.onImageError,
  });

  @override
  Widget build(BuildContext context) {
    final width = isThumbnail ? 64.0 : double.infinity;
    final height = isThumbnail ? 64.0 : 200.0;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: _buildImage(),
      ),
    );
  }

  Widget _buildImage() {
    return Stack(
      children: [
        Center(
          child: CircularProgressIndicator(
            color: Colors.white.withValues(alpha: 0.5),
            strokeWidth: 2,
          ),
        ),
        if (isThumbnail)
          Positioned(
            bottom: 4,
            right: 4,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'thumb',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
      ],
    );
  }
}
