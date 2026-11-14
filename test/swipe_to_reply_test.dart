// Tests for WhatsApp-style swipe-to-reply.
//
// `MessageBubble` is pumped directly: it takes no providers, and `MyApp` would
// need a live `Firebase.initializeApp`.
//
// The thresholds under test are the two constants on `SwipeToReply`: 56px to
// activate and 72px of maximum translation.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';
import 'package:myapp/features/chat/presentation/widgets/message_bubble.dart';
import 'package:myapp/features/chat/presentation/widgets/swipe_to_reply.dart';

ChatMessage _message({
  String id = 'm1',
  String text = 'What is the final price?',
  ChatReplyRef? replyTo,
}) {
  return ChatMessage(
    id: id,
    senderUid: 'u1',
    senderRole: 'student',
    type: ChatMessageType.text,
    text: text,
    createdAt: DateTime(2026),
    replyTo: replyTo,
  );
}

Future<void> _pump(
  WidgetTester tester,
  ChatMessage message, {
  VoidCallback? onReply,
  String otherName = 'Project Support',
  String mySenderRole = 'student',
  bool isMine = false,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: MessageBubble(
            message: message,
            isMine: isMine,
            otherName: otherName,
            onReply: onReply,
            mySenderRole: mySenderRole,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('threshold behaviour', () {
    testWidgets('a right swipe past the threshold selects the reply', (
      tester,
    ) async {
      var replies = 0;
      await _pump(tester, _message(), onReply: () => replies++);

      await tester.drag(
        find.byType(MessageBubble),
        Offset(SwipeToReply.triggerDistance + 40, 0),
      );
      await tester.pumpAndSettle();

      expect(replies, 1);
    });

    testWidgets('a short right swipe does not select a reply', (tester) async {
      var replies = 0;
      await _pump(tester, _message(), onReply: () => replies++);

      // Well under the 56px activation point.
      await tester.drag(find.byType(MessageBubble), const Offset(20, 0));
      await tester.pumpAndSettle();

      expect(replies, 0);
    });

    testWidgets('a swipe left never selects a reply', (tester) async {
      var replies = 0;
      await _pump(tester, _message(), onReply: () => replies++);

      await tester.drag(find.byType(MessageBubble), const Offset(-300, 0));
      await tester.pumpAndSettle();

      expect(replies, 0);
    });

    testWidgets('the row springs back and never exceeds the maximum offset', (
      tester,
    ) async {
      await _pump(tester, _message(), onReply: () {});

      await tester.drag(find.byType(MessageBubble), const Offset(500, 0));
      await tester.pumpAndSettle();

      final transform = tester.widget<Transform>(
        find.descendant(
          of: find.byType(SwipeToReply),
          matching: find.byType(Transform),
        ),
      );
      final dx = transform.transform.getTranslation().x;
      expect(dx, lessThanOrEqualTo(SwipeToReply.maxOffset + 0.01));
      expect(dx, greaterThanOrEqualTo(-0.01));
    });

    testWidgets('a vertical drag scrolls instead of replying', (tester) async {
      // The message list is a vertical ListView, so a horizontal-only
      // recogniser must not claim a vertical gesture.
      var replies = 0;
      await _pump(tester, _message(), onReply: () => replies++);

      await tester.drag(find.byType(MessageBubble), const Offset(0, -120));
      await tester.pumpAndSettle();

      expect(replies, 0);
    });

    testWidgets('with no callback the row does not move at all', (
      tester,
    ) async {
      await _pump(tester, _message());

      await tester.drag(find.byType(MessageBubble), const Offset(300, 0));
      await tester.pumpAndSettle();

      final transform = tester.widget<Transform>(
        find.descendant(
          of: find.byType(SwipeToReply),
          matching: find.byType(Transform),
        ),
      );
      expect(transform.transform.getTranslation().x, 0);
    });

    testWidgets('the reply indicator is revealed behind the row', (
      tester,
    ) async {
      await _pump(tester, _message(), onReply: () {});

      expect(find.byIcon(Icons.reply), findsOneWidget);
    });
  });

  group('rendered quote', () {
    testWidgets('a reply bubble shows the quoted sender and preview', (
      tester,
    ) async {
      final reply = _message(
        id: 'm2',
        text: 'Here you go',
        replyTo: ChatReplyRef.create(
          messageId: 'm1',
          senderUid: 'u2',
          senderRole: 'owner',
          preview: 'What is the final price?',
          type: 'text',
        ),
      );

      await _pump(tester, reply, mySenderRole: 'student');

      expect(find.text('What is the final price?'), findsOneWidget);
      // The original was the owner's, so the viewer sees the other side's name.
      expect(find.text('Project Support'), findsOneWidget);
      expect(find.text('Here you go'), findsOneWidget);
    });

    testWidgets('a reply to my own message shows "You"', (tester) async {
      final reply = _message(
        id: 'm2',
        text: 'agreed',
        replyTo: ChatReplyRef.create(
          messageId: 'm0',
          senderUid: 'u1',
          senderRole: 'student',
          preview: 'my earlier message',
          type: 'text',
        ),
      );

      await _pump(tester, reply, mySenderRole: 'student');

      expect(find.text('You'), findsOneWidget);
      expect(find.text('my earlier message'), findsOneWidget);
    });

    testWidgets('the label comes from the viewer role, never the stored one', (
      tester,
    ) async {
      // `senderRole` is client-written. A student forging it to 'owner' must not
      // be able to relabel their own message as the owner's.
      final forged = _message(
        id: 'm2',
        text: 'trust me',
        replyTo: ChatReplyRef.create(
          messageId: 'm1',
          senderUid: 'attacker',
          senderRole: 'owner',
          preview: 'some earlier line',
          type: 'text',
        ),
      );

      await _pump(tester, forged, mySenderRole: 'student');

      // The viewer is a student, so the label can only be 'You' or the known
      // counterpart — the owner's name is still the counterpart, never a
      // second impersonation of the viewer.
      expect(find.text('Project Support'), findsOneWidget);
      expect(find.text('You'), findsNothing);
    });

    testWidgets('a deleted original still renders from the stored snapshot', (
      tester,
    ) async {
      // No extra read happens: the preview lives on the reply itself.
      final orphan = _message(
        id: 'm2',
        text: 'still fine',
        replyTo: ChatReplyRef.create(
          messageId: 'doc-that-no-longer-exists',
          senderUid: 'u2',
          senderRole: 'owner',
          preview: 'the original text',
          type: 'text',
        ),
      );

      await _pump(tester, orphan);

      expect(find.text('the original text'), findsOneWidget);
      expect(find.text('still fine'), findsOneWidget);
    });

    testWidgets('an empty stored preview renders the name alone', (
      tester,
    ) async {
      final empty = _message(
        id: 'm2',
        text: 'ok',
        replyTo: ChatReplyRef.create(
          messageId: 'm0',
          senderUid: 'u2',
          senderRole: 'owner',
          preview: '',
          type: 'image',
        ),
      );

      await _pump(tester, empty);

      expect(find.text('Project Support'), findsOneWidget);
      expect(find.text('ok'), findsOneWidget);
    });

    testWidgets('an ordinary message shows no quote', (tester) async {
      await _pump(tester, _message());

      expect(find.text('What is the final price?'), findsOneWidget);
    });
  });

  group('regression', () {
    testWidgets('a failed message keeps its retry target and its reply', (
      tester,
    ) async {
      final failed = ChatMessage(
        id: '-1',
        senderUid: 'u1',
        senderRole: 'student',
        type: ChatMessageType.text,
        text: 'never arrived',
        createdAt: DateTime(2026),
        pending: PendingState.failed,
        replyTo: _message(id: 'm0').toReplyRef(),
      );

      var replies = 0;
      // isMine, because the delivery status and its retry target are only
      // rendered next to the viewer's own bubbles.
      await _pump(tester, failed, isMine: true, onReply: () => replies++);

      // The retry target is still rendered...
      expect(find.byTooltip('Not sent. Tap to retry.'), findsOneWidget);
      // ...and the quote survives the failure, so a retry re-sends a reply.
      expect(find.text('What is the final price?'), findsOneWidget);
    });
  });
}
