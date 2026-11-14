// WHY THIS EXISTS: the student-facing ("Project Support") header of the chat
// screen never received an `onBack` callback, while the owner-facing header did.
// The comment above that code says "only the pushed route shows the back arrow",
// but only the owner branch actually honoured it — so a student who opened a
// project's chat from the Collection (Buy) had NO toolbar back button at all and
// could only leave with the system Back gesture. Verified on an emulator, then
// pinned here so the two branches can never drift apart again.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/presentation/screens/chat_screen.dart';
import 'package:myapp/features/chat/providers/chat_providers.dart';
import 'package:myapp/features/notifications/providers/notification_center_providers.dart';

Widget _app({required bool isRoot, String chatId = 'student-1'}) {
  return ProviderScope(
    overrides: [
      // The student (non-owner) side, which is the branch that was broken.
      ownerStatusProvider.overrideWithValue(false),
      currentUidProvider.overrideWithValue(chatId),
      // The bell in the header must not reach for Firestore in a unit test.
      unreadNotificationCountProvider.overrideWithValue(0),
      chatProvider(chatId).overrideWith((ref) => Stream.value(null)),
      chatMessagesProvider(
        chatId,
      ).overrideWith((ref) => Stream.value(const <ChatMessage>[])),
    ],
    child: MaterialApp(home: ChatScreen(chatId: chatId, isRoot: isRoot)),
  );
}

void main() {
  group('chat header back button', () {
    testWidgets('a pushed student chat offers a toolbar back button', (
      tester,
    ) async {
      await tester.pumpWidget(_app(isRoot: false));
      await tester.pumpAndSettle();

      expect(
        find.byIcon(Icons.arrow_back),
        findsOneWidget,
        reason:
            'The pushed student chat must be escapable with the visible '
            'toolbar arrow, not just the system Back gesture.',
      );
    });

    testWidgets('the Messages-tab chat shows no back button', (tester) async {
      // Embedded as the root of the Messages tab there is nothing to go back
      // to, so the arrow must stay hidden.
      await tester.pumpWidget(_app(isRoot: true));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_back), findsNothing);
    });
  });
}
