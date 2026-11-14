import 'package:flutter/material.dart';

class ProjectSkeletonCard extends StatelessWidget {
  const ProjectSkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark
        ? scheme.surfaceContainerHigh.withValues(alpha: 0.9)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.65);
    Widget bar({double? width, required double height, double radius = 8}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: bar(height: double.infinity, radius: 12)),
            const SizedBox(height: 10),
            bar(width: double.infinity, height: 12, radius: 6),
            const SizedBox(height: 8),
            bar(width: 90, height: 14, radius: 6),
            const SizedBox(height: 4),
            bar(width: 70, height: 12, radius: 6),
          ],
        ),
      ),
    );
  }
}
