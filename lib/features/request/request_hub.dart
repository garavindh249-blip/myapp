import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets/hub_tab_bar.dart';
import '../../shared/widgets/lazy_indexed_stack.dart';
import '../collection/providers/collection_providers.dart';
import '../notifications/presentation/widgets/notification_bell.dart';
import '../notifications/presentation/widgets/push_permission_banner.dart';
import 'presentation/widgets/my_requests_page.dart';
import 'presentation/widgets/owner_requests_inbox.dart';
import 'presentation/widgets/project_request_form.dart';
import 'providers/request_providers.dart';

/// Tab 2: Request.
///
/// Student: New Request · My Requests.
/// Owner:   Inbox (unseen or New) · All Requests (search/filter/sort).
///
/// The hub owns the app bar, the notification bell and the top safe area. The
/// embedded pages hide their own app bars so there is no double header.
class RequestHub extends ConsumerStatefulWidget {
  const RequestHub({super.key});

  @override
  ConsumerState<RequestHub> createState() => _RequestHubState();
}

class _RequestHubState extends ConsumerState<RequestHub> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(ownerStatusProvider);
    final unseenRequests = ref.watch(unseenRequestCountProvider);

    final List<HubTabItem> items = isOwner
        ? [
            HubTabItem(label: 'Inbox', badgeCount: unseenRequests),
            const HubTabItem(label: 'All Requests'),
          ]
        : const [
            HubTabItem(label: 'New Request'),
            HubTabItem(label: 'My Requests'),
          ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Request'),
        titleSpacing: 16,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        actions: [NotificationBell()],
        bottom: HubTabBar(
          selectedIndex: _index,
          onSelected: (index) {
            if (index != _index) setState(() => _index = index);
          },
          items: items,
        ),
      ),
      body: PushPermissionBanner(
        child: LazyIndexedStack(
          index: _index,
          children: isOwner
              ? <Widget>[
                  OwnerRequestsInbox(embedded: true, inboxOnly: true),
                  OwnerRequestsInbox(embedded: true),
                ]
              : <Widget>[
                  ProjectRequestForm(embedded: true),
                  MyRequestsPage(embedded: true),
                ],
        ),
      ),
    );
  }
}
