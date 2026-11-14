import 'package:flutter/material.dart';

class SaveIcon extends StatelessWidget {
  final bool saved;
  final double size;

  SaveIcon({super.key, required this.saved, this.size = 24});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Icon(
      saved ? Icons.bookmark : Icons.bookmark_border,
      color: saved ? scheme.primary : scheme.onSurfaceVariant,
      size: size,
    );
  }
}
