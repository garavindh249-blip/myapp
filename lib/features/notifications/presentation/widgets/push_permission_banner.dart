import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/push_diagnostics.dart';
import '../../services/token_registration_service.dart';

/// The single push-registration service, shared by Home, Profile and the
/// Notification status screen.
///
/// It is handed the SAME [PushDiagnostics] instance the screen renders, so
/// pressing a button on that screen immediately updates what the screen shows.
final pushRegistrationServiceProvider = Provider<PushRegistrationService>(
  (ref) =>
      PushRegistrationService(diagnostics: ref.watch(pushDiagnosticsProvider)),
);

/// CHANGED (Step 10): notifications are no longer a switch.
///
/// On first arrival at Home this asks for the notification permission ONCE and
/// then registers the device token silently. There is no on/off control in the
/// app: push either works or the operating system says no, and the only remedy
/// for "no" is the OS settings screen.
///
/// WEB vs ANDROID DIFFERENCE, and it is not a detail:
///
///  * Chrome refuses a permission request that did not come from a user
///    gesture, so the web build only ever shows a button.
///  * Android shows its own dialog the first time and silently returns
///    "denied" afterwards, so asking automatically is both allowed and
///    harmless.
class PushPermissionBanner extends ConsumerStatefulWidget {
  PushPermissionBanner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PushPermissionBanner> createState() =>
      _PushPermissionBannerState();
}

class _PushPermissionBannerState extends ConsumerState<PushPermissionBanner> {
  /// One automatic request per app session. Android only ever shows one dialog
  /// anyway, so re-asking on every Home build would be noise.
  static bool _askedThisSession = false;

  bool _busy = false;
  bool _dismissed = false;
  PushPermission _permission = PushPermission.unknown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onFirstArrival());
  }

  Future<void> _onFirstArrival() async {
    if (!mounted) return;
    final service = ref.read(pushRegistrationServiceProvider);

    // Reading the state is harmless everywhere and is what decides whether a
    // banner is needed at all.
    final current = await service.currentPermission();
    if (!mounted) return;
    setState(() => _permission = current);

    // Already allowed: just make sure the token is registered, silently.
    if (current == PushPermission.granted) {
      unawaited(service.registerSilently());
      return;
    }

    // Web must never auto-ask; the banner's button is the gesture.
    if (kIsWeb) return;

    if (_askedThisSession) return;
    _askedThisSession = true;

    setState(() => _busy = true);
    final result = await service.requestAndRegister();
    if (!mounted) return;
    setState(() {
      _permission = result;
      _busy = false;
    });

    if (kDebugMode) {
      debugPrint('[push] first-arrival permission=${result.name}');
    }
  }

  Future<void> _askManually() async {
    if (_busy) return;
    setState(() => _busy = true);

    final service = ref.read(pushRegistrationServiceProvider);
    final result = await service.requestAndRegister();
    if (!mounted) return;
    setState(() {
      _permission = result;
      _busy = false;
    });

    if (kDebugMode) debugPrint('[push] manual permission=${result.name}');
  }

  /// Opens the OS settings page for this app.
  ///
  /// On Android a permission the user refused can ONLY be changed here; the app
  /// has no way to re-prompt. On the web there is no such page, so the site
  /// settings are left to the browser's own UI.
  Future<void> _openSettings() async {
    if (kIsWeb) return;
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse('app-settings:'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Open your phone Settings, then Apps, then this app.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (_shouldShowBanner)
          Flexible(
            flex: 0,
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: _buildBanner(context),
            ),
          ),
        Expanded(child: widget.child),
      ],
    );
  }

  bool get _shouldShowBanner {
    if (_dismissed || _busy) return false;
    if (_permission == PushPermission.granted) return false;
    if (_permission == PushPermission.unavailable) return false;
    return true;
  }

  Widget _buildBanner(BuildContext context) {
    final denied = _permission == PushPermission.denied;
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.notifications_active_outlined,
              size: 20,
              color: scheme.primary,
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  denied
                      ? 'Notifications are turned off for this app'
                      : 'Turn on notifications',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  denied
                      ? 'You will still see everything inside the app, but you '
                            'will not be told about new messages while it is closed.'
                      : 'Get told when someone replies to you, or a request is '
                            'updated. You can turn this off later in your settings.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: 10),
                // Denied can only be fixed in the OS settings; otherwise this
                // is the gesture Chrome requires.
                if (denied)
                  FilledButton.tonal(
                    onPressed: _openSettings,
                    style: FilledButton.styleFrom(
                      minimumSize: Size(0, 48),
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Open settings',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  )
                else
                  FilledButton.tonal(
                    onPressed: _busy ? null : _askManually,
                    style: FilledButton.styleFrom(
                      minimumSize: Size(0, 48),
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Turn on',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => setState(() => _dismissed = true),
            icon: Icon(Icons.close, size: 18),
            color: scheme.onSurfaceVariant,
            visualDensity: VisualDensity.compact,
            tooltip: 'Dismiss',
          ),
        ],
      ),
    );
  }
}
