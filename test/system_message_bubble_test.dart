// Widget tests for the automatic purchase card's sender label.
//
// The product requires the card to read "Admin" (it used to read "Automatic
// message"). This is a PRESENTATION-ONLY change: the stored sender identity is
// still `senderRole: 'system'`, and the message body is unchanged. The test
// pins the visible label and, just as importantly, pins that the old wording is
// gone.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';
import 'package:myapp/features/chat/presentation/widgets/system_message_bubble.dart';
import 'package:myapp/features/payments/data/payment_api.dart';
import 'package:myapp/features/payments/providers/payment_providers.dart';

const String _autoText =
    'Thank you for your interest! Complete the payment below to get the '
    'complete project.';

ChatMessage _systemMessage() {
  return ChatMessage(
    id: 'autoBuy_p1',
    senderUid: 'system',
    // The stored identity is deliberately UNCHANGED by the label rename.
    senderRole: 'system',
    type: ChatMessageType.system,
    text: _autoText,
    createdAt: DateTime(2026, 1, 1),
    projectId: 'p1',
    project: const ChatProjectRef(id: 'p1', title: 'Demo Project', price: 499),
  );
}

Widget _wrap(ChatMessage message) {
  return ProviderScope(
    // The purchase-status call is a network round trip; a not-owned status makes
    // the card render its Pay button without touching Firebase.
    overrides: [
      purchaseStatusProvider(
        'p1',
      ).overrideWith((ref) async => const PurchaseStatus.none('p1')),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SystemMessageBubble(
          message: message,
          projectTitle: 'Demo Project',
          amountLabel: '₹499',
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('system card shows the Admin label', (tester) async {
    await tester.pumpWidget(_wrap(_systemMessage()));
    await tester.pump();

    expect(find.text('Admin'), findsOneWidget);
  });

  testWidgets('system card no longer shows the old label', (tester) async {
    await tester.pumpWidget(_wrap(_systemMessage()));
    await tester.pump();

    expect(find.text('Automatic message'), findsNothing);
  });

  testWidgets('the message body is unchanged', (tester) async {
    await tester.pumpWidget(_wrap(_systemMessage()));
    await tester.pump();

    expect(find.text(_autoText), findsOneWidget);
  });

  testWidgets('the project title and price are still shown', (tester) async {
    await tester.pumpWidget(_wrap(_systemMessage()));
    await tester.pump();

    expect(find.text('Demo Project'), findsOneWidget);
    expect(find.text('₹499'), findsOneWidget);
  });
}
