import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../notifications/presentation/widgets/notification_bell.dart';
import '../../providers/collection_providers.dart';
import 'owner_upload_button.dart';

/// Header of the Explore / All Projects view.
///
/// The search field is always visible. In standalone mode the title and action
/// row sit above it; when embedded in [ExploreHub] the hub owns the app bar and
/// only the search field is shown here.
class CollectionHeader extends ConsumerWidget {
  final TextEditingController searchController;

  /// When true, show only the search field (no title, no actions). The hub
  /// provides the app bar/title/actions above.
  final bool embedded;

  const CollectionHeader({
    super.key,
    required this.searchController,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(ownerStatusProvider);
    final scheme = Theme.of(context).colorScheme;

    final searchField = TextField(
      controller: searchController,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search projects...',
        prefixIcon: Icon(Icons.search_rounded, color: scheme.primary),
        isDense: true,
      ),
      onChanged: (value) =>
          ref.read(searchQueryProvider.notifier).state = value.trim(),
    );

    if (embedded) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: searchField,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Explore',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              // Visible only for the owner; anonymous Skip-login students and
              // other Google accounts never see it.
              if (isOwner) OwnerUploadButton(),
              // Top right of the Explore header too, same reusable widget as
              // every other screen, so the badge can never disagree between
              // them.
              NotificationBell(),
            ],
          ),
          const SizedBox(height: 12),
          searchField,
        ],
      ),
    );
  }
}
