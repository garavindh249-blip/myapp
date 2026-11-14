import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/collection_providers.dart';

class OwnerUploadButton extends ConsumerWidget {
  OwnerUploadButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(ownerStatusProvider);

    return IconButton(
      icon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.add_circle_outline, size: 24),
          SizedBox(width: 6),
          Text('Upload', style: TextStyle(fontSize: 14)),
        ],
      ),
      onPressed: isOwner ? () => context.go('/upload') : null,
    );
  }
}
