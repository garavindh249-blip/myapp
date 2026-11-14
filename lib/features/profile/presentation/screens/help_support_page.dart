import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../chat/providers/chat_providers.dart';
import '../../constants/app_info.dart';
import '../widgets/profile_state_views.dart';

/// Help & Support: a way into the chat, the FAQ, and an optional WhatsApp
/// button that stays hidden until a number is configured.
class HelpSupportPage extends ConsumerWidget {
  HelpSupportPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(currentUidProvider);
    final isOwner = ref.watch(ownerStatusProvider);

    return Scaffold(
      appBar: ProfileAppBar(title: 'Help & Support'),
      body: ListView(
        padding: EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Need help?',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    isOwner
                        ? 'Students message you here. Open the Messages tab to '
                              'reply to a conversation.'
                        : 'Ask anything about a project. You will get a reply '
                              'in the same chat.',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  SizedBox(height: 16),
                  if (isOwner)
                    OutlinedButton.icon(
                      onPressed: () => context.go('/home'),
                      icon: Icon(Icons.forum_outlined),
                      label: Text('Go to Messages'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.primary,
                        side: BorderSide(color: Theme.of(context).colorScheme.primary),
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: uid == null
                          ? null
                          : () => context.push('/chat/$uid'),
                      icon: Icon(Icons.chat_bubble_outline),
                      label: Text('Chat with me'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        padding: EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  if (_showWhatsApp) ...[
                    SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _openWhatsApp(context),
                      icon: Icon(Icons.chat_outlined),
                      label: Text(AppInfo.whatsappLabel),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.primary,
                        side: BorderSide(color: Theme.of(context).colorScheme.primary),
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      AppInfo.whatsappNote,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SizedBox(height: 20),
          Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Common questions',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < AppInfo.faq.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 16, endIndent: 16),
                  ExpansionTile(
                    title: Text(
                      AppInfo.faq[i].question,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          AppInfo.faq[i].answer,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Hidden until a number is set in [AppInfo.supportWhatsappNumber].
  static bool get _showWhatsApp =>
      AppInfo.supportWhatsappNumber.trim().isNotEmpty;

  Future<void> _openWhatsApp(BuildContext context) async {
    final number = AppInfo.supportWhatsappNumber.trim();
    final uri = Uri.parse('https://wa.me/$number');

    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }

    if (!opened) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Could not open WhatsApp on this device.'),
          ),
        );
    }
  }
}
