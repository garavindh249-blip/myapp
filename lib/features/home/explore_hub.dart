import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets/hub_tab_bar.dart';
import '../../shared/widgets/lazy_indexed_stack.dart';
import '../collection/collection_tab.dart';
import '../collection/presentation/widgets/owner_upload_button.dart';
import '../collection/providers/collection_providers.dart';
import '../notifications/presentation/widgets/notification_bell.dart';
import '../profile/presentation/screens/my_purchases_page.dart';
import '../profile/presentation/screens/saved_projects_page.dart';

/// Tab 1: Explore.
///
/// Every user gets the same first tab. The sub-options are:
///   0. All Projects — the existing Collection tab (search + category chips).
///   1. Saved       — the existing Saved Projects page, without its own app bar.
///   2. Purchased   — the existing My Purchases page, without its own app bar.
///
/// The hub owns the app bar, actions and the top safe area. Embedded child
/// content does not render its own title/actions so there is no double header.
class ExploreHub extends ConsumerStatefulWidget {
  const ExploreHub({super.key});

  @override
  ConsumerState<ExploreHub> createState() => _ExploreHubState();
}

class _ExploreHubState extends ConsumerState<ExploreHub> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(ownerStatusProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore'),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        actions: [
          if (isOwner) OwnerUploadButton(),
          NotificationBell(),
        ],
        bottom: HubTabBar(
          selectedIndex: _index,
          onSelected: (index) {
            if (index != _index) setState(() => _index = index);
          },
          items: const [
            HubTabItem(label: 'All Projects'),
            HubTabItem(label: 'Saved'),
            HubTabItem(label: 'Purchased'),
          ],
        ),
      ),
      body: LazyIndexedStack(
        index: _index,
        children: [
          CollectionTab(embedded: true),
          SavedProjectsPage(embedded: true),
          MyPurchasesPage(embedded: true),
        ],
      ),
    );
  }
}
