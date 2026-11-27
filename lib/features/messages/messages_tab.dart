import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/presentation/screens/chat_screen.dart';
import '../chat/presentation/screens/owner_inbox_screen.dart';
import '../chat/providers/chat_providers.dart';

/// Messages tab.
///
/// Student -> their single chat, opened directly.
/// Owner   -> the inbox of every student conversation.
class MessagesTab extends ConsumerWidget {
  MessagesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(ownerStatusProvider)) return OwnerInboxScreen();

    final uid = ref.watch(currentUidProvider);
    if (uid == null) {
      // Guests get the real conversation surface (empty state + composer).
      // Sending is the protected action, so the composer stays usable and the
      // login prompt appears only when they actually tap Send.
      return ChatScreen(chatId: 'guest', isRoot: true);
    }

    // No back arrow and no nested Scaffold: this IS the tab, not a pushed page.
    return ChatScreen(chatId: uid, isRoot: true);
  }
}
