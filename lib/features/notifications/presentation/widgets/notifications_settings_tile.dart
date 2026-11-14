import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collection/providers/collection_providers.dart'
    show ownerStatusProvider;
import 'push_permission_banner.dart' show pushRegistrationServiceProvider;

/// The "Send test notification" row.
///
/// CHANGED (Step 10). This used to be a switch plus a "Re-register this device"
/// button plus an explanation block. All of that is gone:
///
///  * There is no on/off switch any more. Push is registered silently on first
///    arrival at Home, and the only thing the user controls is the operating
///    system's permission.
///  * The old buttons are removed with it, so the Profile tab no longer
///    duplicates what Home already does.
///  * The row is OWNER-ONLY. It is a developer diagnostic, and pressing it costs
///    a function invocation, so a student has no use for it.
///
/// What it now does is call `send-push` with type "test", which always targets
/// the caller's own devices, and shows the server's reason in plain words.
class NotificationsSettingsTile extends ConsumerStatefulWidget {
  NotificationsSettingsTile({super.key});

  @override
  ConsumerState<NotificationsSettingsTile> createState() =>
      _NotificationsSettingsTileState();
}

class _NotificationsSettingsTileState
    extends ConsumerState<NotificationsSettingsTile> {
  bool _sending = false;

  Future<void> _sendTest() async {
    if (_sending) return;
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _sending = true);
    try {
      final result = await ref
          .read(pushRegistrationServiceProvider)
          .sendTestPush();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: result.ok ? null : Color(0xFFE5484D),
            duration: Duration(seconds: 6),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Could not reach the server. Check your connection.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Hidden entirely for a student, rather than disabled: a visible but dead
    // developer tool is worse than no tool.
    final isOwner = ref.watch(ownerStatusProvider);
    if (!isOwner) return SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: OutlinedButton.icon(
        onPressed: _sending ? null : _sendTest,
        icon: _sending
            ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Icons.send_outlined, size: 16),
        label: Text(
          'Send test notification',
          style: TextStyle(fontSize: 13),
        ),
      ),
    );
  }
}
