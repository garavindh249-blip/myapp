import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/collection_providers.dart';

class OwnerUploadButton extends ConsumerWidget {
  const OwnerUploadButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(ownerStatusProvider);

    return Tooltip(
      message: 'Upload Project',
      child: IconButton(
        icon: const Icon(Icons.add_circle_outline, size: 24),
        onPressed: isOwner ? () => context.go('/upload') : null,
      ),
    );
  }
}
