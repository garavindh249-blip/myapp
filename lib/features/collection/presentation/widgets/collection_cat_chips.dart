import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_category_chips.dart';
import '../../providers/collection_providers.dart';

class CollectionCatChips extends ConsumerWidget {
  CollectionCatChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedCategoryProvider);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: AppCategoryChips(
        selected: selected,
        showAll: true,
        onSelected: (category) {
          ref.read(selectedCategoryProvider.notifier).state = category;
        },
      ),
    );
  }
}
