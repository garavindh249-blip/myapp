import 'package:flutter/material.dart';

import 'project_skeleton_card.dart';

class SkeletonCollectionGrid extends StatelessWidget {
  const SkeletonCollectionGrid({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final crossAxisCount = width >= 1100
            ? 4
            : width >= 760
            ? 3
            : 2;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final baseAspect = crossAxisCount >= 3 ? 0.82 : 0.76;
        final aspectRatio = (baseAspect - (textScale - 1.0) * 0.14).clamp(
          0.50,
          baseAspect,
        );
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: aspectRatio,
          ),
          itemCount: crossAxisCount * 2,
          itemBuilder: (context, index) => const ProjectSkeletonCard(),
        );
      },
    );
  }
}
