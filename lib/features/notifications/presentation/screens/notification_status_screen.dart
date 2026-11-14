import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/push_diagnostics.dart';
import '../../services/token_registration_service.dart' show PushPermission;
import '../widgets/push_permission_banner.dart';

/// "Notification status" — the on-screen proof of what push is doing.
///
/// WHY THIS EXISTS. Every earlier diagnostic lived behind `if (kDebugMode)`.
/// That constant is a compile-time `false` in a release build, so on the APK
/// that is actually installed every log line was compiled out. "Notifications
/// do not arrive" therefore had no observable cause anywhere: not in the app,
/// not in logcat. This screen is the primary proof and it works in release.
///
/// VISIBLE TO EVERY SIGNED-IN USER, not just the owner, because the student
/// side is where push is most often broken and a student is the only person who
/// can tell you what their own device is doing.
///
/// ⚠️ REMOVE OR HIDE BEFORE THE PLAY STORE RELEASE. A shipped diagnostics
/// screen tells a reviewer the app is unfinished, and it invites abuse. See
/// docs/release-checklist.md.
class NotificationStatusScreen extends ConsumerStatefulWidget {
  NotificationStatusScreen({super.key});

  @override
  ConsumerState<NotificationStatusScreen> createState() =>
      _NotificationStatusScreenState();
}

class _NotificationStatusScreenState
    extends ConsumerState<NotificationStatusScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Re-read the permission so the row is right even if nothing has been
    // attempted this session.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final service = ref.read(pushRegistrationServiceProvider);
      final permission = await service.currentPermission();
      if (!mounted) return;
      ref.read(pushDiagnosticsProvider).permission = permission;
    });
  }

  Future<void> _register() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = ref.read(pushRegistrationServiceProvider);
      final permission = await service.requestAndRegister();
      if (!mounted) return;
      ref.read(pushDiagnosticsProvider).permission = permission;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              permission == PushPermission.granted
                  ? 'Registered this device.'
                  : 'Permission not granted.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(pushDiagnosticsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text('Notification status'),
          elevation: 0,
      ),
      body: ListView(
        padding: EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'This screen is for testing. It shows why a notification '
                    'did or did not arrive.',
                    style: TextStyle(fontSize: 13, height: 1.4),
                  ),
                  SizedBox(height: 14),
                  _row('Permission', switch (d.permission) {
                    PushPermission.granted => 'Granted',
                    PushPermission.denied => 'Denied',
                    PushPermission.unavailable => 'Unavailable on this device',
                    PushPermission.unknown => 'Unknown',
                  }, ok: d.permission == PushPermission.granted),
                  _row(
                    'Token on this device',
                    d.tokenPrefix == null
                        ? 'None registered'
                        : '${d.tokenPrefix}… (${d.tokenLength} chars)',
                    ok: d.tokenPrefix != null,
                  ),
                  _row(
                    'Last register-token',
                    d.lastRegisterReason == null
                        ? 'Not tried yet'
                        : '${pushReasonLabel(d.lastRegisterReason)}'
                              '${_ago(d.lastRegisterAt)}',
                    ok: d.lastRegisterReason == 'sent',
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 12),
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Last push attempt',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 12),
                  _row(
                    'Last send-push',
                    d.lastSendReason == null
                        ? 'Not tried yet'
                        : '${pushReasonLabel(d.lastSendReason)}'
                              '${_ago(d.lastSendAt)}',
                    ok: d.lastSendReason == 'sent',
                  ),
                  _row(
                    'Tokens / sent / failed',
                    '${d.lastTokens} / ${d.lastSent} / ${d.lastFailed}',
                  ),
                  // FCM's own code, so a rejection is diagnosed rather than
                  // guessed at. Status strings only, never the error body.
                  _row(
                    'FCM status',
                    d.fcmStatus == null
                        ? 'n/a'
                        : '${d.fcmStatus}'
                              '${d.fcmHttpStatus != null ? ' (HTTP ${d.fcmHttpStatus})' : ''}',
                    ok: d.fcmStatus == null,
                  ),
                  // Only meaningful when this account was pushing TO the owner.
                  if (d.ownerResolved != null)
                    _row(
                      'Owner resolved',
                      '${d.ownerResolved == true ? 'Yes' : 'No'}'
                          '${d.ownerTokenRows != null ? ', token rows: ${d.ownerTokenRows}' : ''}',
                      ok: d.ownerResolved == true,
                    ),
                  if (d.transportError != null)
                    _row(
                      'Transport',
                      'Could not reach ${d.transportError}',
                      ok: false,
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _register,
                  icon: _busy
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.save_outlined, size: 16),
                  label: Text(
                    'Register this device now',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _test,
                  icon: _busy
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.send_outlined, size: 16),
                  label: Text(
                    'Send test to this device',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          Text(
            'The test button only ever targets THIS account\'s own devices, '
            'and is limited to 5 per hour.',
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool? ok}) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ok == false
                    ? Color(0xFFE5484D)
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "2m ago" style suffix, so a stale reading is obvious.
  String _ago(DateTime? at) {
    if (at == null) return '';
    final seconds = DateTime.now().difference(at).inSeconds;
    if (seconds < 60) return ' (${seconds}s ago)';
    if (seconds < 3600) return ' (${seconds ~/ 60}m ago)';
    return ' (${seconds ~/ 3600}h ago)';
  }
}
