import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../constants/project_constants.dart';
import '../../providers/collection_providers.dart';

/// Domain chip row under the Explore search bar.
///
/// If visible domains contain nothing except 'Other' (no real domain exists yet),
/// render TYPE chips instead (All / Template / Web App / Android App).
class DomainChips extends ConsumerWidget {
  const DomainChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final domains = ref.watch(visibleDomainsProvider);
    final scheme = Theme.of(context).colorScheme;

    final hasOnlyOther = domains.isEmpty || (domains.length == 1 && domains.first == 'Other');

    if (hasOnlyOther) {
      final selectedCategory = ref.watch(selectedCategoryProvider);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DomainChip(
              label: 'All',
              selected: selectedCategory == null,
              scheme: scheme,
              onTap: () => ref.read(selectedCategoryProvider.notifier).state = null,
            ),
            for (final cat in projectCategories) ...[
              const SizedBox(width: 8),
              _DomainChip(
                label: projectCategoryLabel(cat),
                selected: selectedCategory == cat,
                scheme: scheme,
                onTap: () => ref.read(selectedCategoryProvider.notifier).state = cat,
              ),
            ],
          ],
        ),
      );
    }

    final selectedDomain = ref.watch(selectedDomainProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DomainChip(
            label: 'All',
            selected: selectedDomain == null,
            scheme: scheme,
            onTap: () => ref.read(selectedDomainProvider.notifier).state = null,
          ),
          for (final domain in domains) ...[
            const SizedBox(width: 8),
            _DomainChip(
              label: domain,
              selected: selectedDomain == domain,
              scheme: scheme,
              onTap: () =>
                  ref.read(selectedDomainProvider.notifier).state = domain,
            ),
          ],
        ],
      ),
    );
  }
}

class _DomainChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ColorScheme scheme;
  final VoidCallback onTap;

  const _DomainChip({
    required this.label,
    required this.selected,
    required this.scheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? scheme.onPrimary : scheme.onSurface,
      ),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: scheme.primary,
      backgroundColor: scheme.surface,
      side: BorderSide(
        color: selected ? scheme.primary : scheme.outlineVariant,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      visualDensity: VisualDensity.compact,
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}
