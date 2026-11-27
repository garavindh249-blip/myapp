import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/platform/browser_back_guard.dart';
import '../../core/router/app_router.dart';
import '../chat/providers/chat_providers.dart';
import '../messages/messages_tab.dart';
import '../profile/profile_tab.dart';
import '../request/providers/request_providers.dart';
import '../request/request_hub.dart';
import 'explore_hub.dart';

class HomeShell extends ConsumerStatefulWidget {
  HomeShell({super.key, this.initialTabIndex});

  final int? initialTabIndex;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with SingleTickerProviderStateMixin {
  /// The tab the shell is showing. Seeded from [homeTabIndexProvider] so a
  /// notification tap can select the Request tab from outside the widget tree.
  int _index = 0;

  /// Absorbs the browser's Back button on web, where it is not a route pop and
  /// therefore never reaches the [PopScope] below. A no-op on mobile/desktop.
  final BrowserBackGuard _backGuard = createBrowserBackGuard();

  late final AnimationController _navBarController;
  bool _keyboardOpen = false;

  /// Material 3 NavigationBar default height (content, excluding safe area).
  static const double _navBarContentHeight = 68;

  @override
  void initState() {
    super.initState();
    if (widget.initialTabIndex != null) {
      _index = widget.initialTabIndex!;
    }
    _backGuard.install(_handleBrowserBack);
    _navBarController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 200),
          value: 1,
        )..addListener(() {
          if (mounted) setState(() {});
        });
  }

  @override
  void dispose() {
    _navBarController.dispose();
    _backGuard.dispose();
    super.dispose();
  }

  void _syncKeyboard(bool open) {
    if (open == _keyboardOpen) return;
    _keyboardOpen = open;
    if (open) {
      _navBarController.reverse();
    } else {
      _navBarController.forward();
    }
  }

  /// Back means "up one level": from any interior tab, land on the first one.
  void _showFirstTab() {
    if (!mounted || _index == 0) return;
    setState(() => _index = 0);
  }

  /// The web Back button, on its way to the shell.
  ///
  /// Returns false — "not mine" — in two cases, so this never fights another
  /// handler:
  ///  * a pushed sub-page is open (About, a project, a chat): go_router pops it
  ///    and the tab must stay where it was;
  ///  * the shell is already on its first tab: Back leaves the app, which is
  ///    what Android does at the root too.
  bool _handleBrowserBack() {
    if (!mounted) return false;
    if (GoRouter.of(context).canPop()) return false;
    if (_index == 0) return false;
    setState(() => _index = 0);
    return true;
  }

  /// Single place that changes the tab, so the back guard is always told about
  /// it (it needs to know when an interior tab becomes visible).
  ///
  /// Guests are welcome on every tab. Request and Messages open normally; the
  /// protected action inside them (submitting the form, sending a message) is
  /// what asks for an account.
  void _selectTab(int index) {
    if (index != _index) setState(() => _index = index);
    _backGuard.tabChanged(index);
  }

  /// Unread-count badge, used by both the Messages and Requests tabs.
  static Widget _messagesIcon(IconData icon, int unread) {
    return Badge(
      isLabelVisible: unread > 0,
      label: Text(unread > 9 ? '9+' : '$unread'),
      child: Icon(icon),
    );
  }

  // Every bottom tab is a hub. Explore is first for everyone.
  static final _tabs = <Widget>[
    ExploreHub(),
    RequestHub(),
    MessagesTab(),
    ProfileTab(),
  ];

  @override
  Widget build(BuildContext context) {
    // Unread messages for whichever side this device is.
    final unread = ref.watch(unreadTotalProvider);

    // The owner also gets a Requests tab, badged with the unseen count. It
    // reads the SAME live stream as the inbox, so this is not a second query.
    final isOwner = ref.watch(ownerStatusProvider);
    final unseenRequests = ref.watch(unseenRequestCountProvider);

    // A cold-start tap sets this before the shell is ever built, so the value
    // is read as well as listened to.
    final requested = ref.watch(homeTabIndexProvider);
    if (requested >= 0 && requested != _index) {
      final target = requested;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(homeTabIndexProvider.notifier).state = -1;
        _selectTab(target);
      });
    }

    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    _syncKeyboard(keyboardOpen);

    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final navBarFullHeight = _navBarContentHeight + bottomInset;
    final factor = _navBarController.value.clamp(0.0, 1.0);
    final navBarHeight = navBarFullHeight * factor;

    final navDestinations = <Widget>[
      NavigationDestination(
        icon: Icon(Icons.explore_outlined),
        selectedIcon: Icon(Icons.explore),
        label: 'Explore',
      ),
      if (isOwner)
        NavigationDestination(
          icon: _messagesIcon(Icons.inbox_outlined, unseenRequests),
          selectedIcon: _messagesIcon(Icons.inbox, unseenRequests),
          label: 'Requests',
        )
      else
        NavigationDestination(
          icon: Icon(Icons.edit_note_outlined),
          selectedIcon: Icon(Icons.edit_note),
          label: 'Request Project',
        ),
      NavigationDestination(
        icon: _messagesIcon(Icons.chat_bubble_outline, unread),
        selectedIcon: _messagesIcon(Icons.chat_bubble, unread),
        label: 'Messages',
      ),
      NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: 'Profile',
      ),
    ];

    final railDestinations = <NavigationRailDestination>[
      NavigationRailDestination(
        icon: Icon(Icons.explore_outlined),
        selectedIcon: Icon(Icons.explore),
        label: Text('Explore'),
      ),
      if (isOwner)
        NavigationRailDestination(
          icon: _messagesIcon(Icons.inbox_outlined, unseenRequests),
          selectedIcon: _messagesIcon(Icons.inbox, unseenRequests),
          label: Text('Requests'),
        )
      else
        NavigationRailDestination(
          icon: Icon(Icons.edit_note_outlined),
          selectedIcon: Icon(Icons.edit_note),
          label: Text('Request'),
        ),
      NavigationRailDestination(
        icon: _messagesIcon(Icons.chat_bubble_outline, unread),
        selectedIcon: _messagesIcon(Icons.chat_bubble, unread),
        label: Text('Messages'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: Text('Profile'),
      ),
    ];

    final navigationBar = NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: _selectTab,
      destinations: navDestinations,
    );

    // At rest (fully visible) render the bar naturally so system bottom inset /
    // safe-area padding is never clipped. Animate only while hiding/showing.
    final bottomNavigationBar = _navBarController.isCompleted
        ? navigationBar
        : SizedBox(
            height: navBarHeight,
            child: ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: factor,
                child: SizedBox(height: navBarFullHeight, child: navigationBar),
              ),
            ),
          );

    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktopOrTablet = screenWidth >= 768;

    if (isDesktopOrTablet) {
      return PopScope(
        canPop: _index == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _showFirstTab();
        },
        child: Scaffold(
          body: Row(
            children: [
              NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: _selectTab,
                labelType: NavigationRailLabelType.all,
                destinations: railDestinations,
              ),
              const VerticalDivider(thickness: 1, width: 1),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1600),
                    child: IndexedStack(index: _index, children: _tabs),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      // Android system back must walk UP the tab hierarchy before it leaves
      // the app. The four tabs are an IndexedStack on the single `/home`
      // route, so without this the back gesture found nothing to pop (the
      // location was set with `go`) and the FIRST press closed the app from any
      // tab. Here: back from Explore/Messages/Profile returns to the first
      // tab; back at the first tab falls through to the platform (exit), which
      // is the correct root behaviour.
      //
      // This covers the SYSTEM back button. On web that button is the browser's
      // own history and never reaches here, which is what [_backGuard] is for;
      // both paths end in [_showFirstTab] so the two platforms agree.
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _showFirstTab();
      },
      child: Scaffold(
        body: IndexedStack(index: _index, children: _tabs),
        bottomNavigationBar: bottomNavigationBar,
      ),
    );
  }
}
