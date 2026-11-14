// Widget tests for the two behaviours this change had to guarantee:
//
//  1. Seeding a draft into the composer must NEVER send it.
//  2. The composer's reply preview must appear and cancel cleanly.
//
// `ChatInputBar` is pumped directly rather than through `MyApp`, which needs a
// live `Firebase.initializeApp` (see account_deletion_test.dart).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/core/theme/app_theme.dart';
import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';
import 'package:myapp/features/chat/presentation/widgets/chat_input_bar.dart';

ChatMessage _text(String text, {String senderUid = 'u1'}) {
  return ChatMessage(
    id: 'm0',
    senderUid: senderUid,
    senderRole: 'student',
    type: ChatMessageType.text,
    text: text,
    createdAt: DateTime(2026),
  );
}

Future<void> _pump(WidgetTester tester, ChatInputBar bar) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: AppTheme.background,
        body: Align(alignment: Alignment.topCenter, child: bar),
      ),
    ),
  );
}

void main() {
  group('draft seeding never sends', () {
    testWidgets('the draft is visible in the composer', (tester) async {
      var sent = 0;
      await _pump(
        tester,
        ChatInputBar(
          onSend: (_) => sent++,
          initialText: 'Hi, I want this project: Solar.',
        ),
      );

      expect(find.text('Hi, I want this project: Solar.'), findsOneWidget);
      expect(sent, 0, reason: 'seeding a controller must not send');
    });

    testWidgets('rebuilds do not overwrite text the user edited', (
      tester,
    ) async {
      var sent = 0;
      Widget build() => MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: ChatInputBar(
              onSend: (_) => sent++,
              initialText: 'original draft',
            ),
          ),
        ),
      );

      await tester.pumpWidget(build());

      await tester.enterText(find.byType(TextField), 'edited by the user');
      await tester.pump();

      // Several rebuilds, exactly like a live Firestore stream pushing updates.
      for (var i = 0; i < 5; i++) {
        await tester.pumpWidget(build());
      }

      expect(find.text('edited by the user'), findsOneWidget);
      expect(find.text('original draft'), findsNothing);
      expect(sent, 0);
    });

    testWidgets('Send is invoked only by an explicit tap', (tester) async {
      final sent = <String>[];
      await _pump(
        tester,
        ChatInputBar(onSend: sent.add, initialText: '  my draft  '),
      );

      expect(sent, isEmpty);

      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(sent, ['my draft'], reason: 'the draft is sent trimmed, once');
    });

    testWidgets('a null draft leaves the composer empty and showing the mic', (
      tester,
    ) async {
      var sent = 0;
      await _pump(tester, ChatInputBar(onSend: (_) => sent++));

      expect(find.text('Type your message...'), findsOneWidget);
      expect(find.byTooltip('Record a voice message'), findsOneWidget);
      expect(sent, 0);
    });

    testWidgets('an empty or whitespace draft is ignored', (tester) async {
      await _pump(tester, ChatInputBar(onSend: (_) {}, initialText: '   '));

      // Nothing was seeded, so the bar still offers the microphone.
      expect(find.byTooltip('Record a voice message'), findsOneWidget);
    });

    testWidgets('an over-long draft is clamped to the field limit', (
      tester,
    ) async {
      await _pump(
        tester,
        ChatInputBar(onSend: (_) {}, initialText: 'z' * 5000),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text.length, kChatInputMaxChars);
    });

    testWidgets('the draft does not steal focus or open the keyboard', (
      tester,
    ) async {
      await _pump(tester, ChatInputBar(onSend: (_) {}, initialText: 'draft'));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode!.hasFocus, isFalse);
    });
  });

  group('reply preview strip', () {
    testWidgets('is hidden until a message is selected', (tester) async {
      await _pump(tester, ChatInputBar(onSend: (_) {}));

      expect(find.text('Cancel reply'), findsNothing);
    });

    testWidgets('shows the sender and a one-line preview', (tester) async {
      await _pump(
        tester,
        ChatInputBar(
          onSend: (_) {},
          replyTo: _text('What is the final price?'),
          replySenderLabel: 'Project Support',
          onCancelReply: () {},
        ),
      );

      expect(find.text('Project Support'), findsOneWidget);
      expect(find.text('What is the final price?'), findsOneWidget);
      expect(find.byTooltip('Cancel reply'), findsOneWidget);
    });

    testWidgets('cancelling clears the selection but keeps the typed text', (
      tester,
    ) async {
      var cancelled = 0;
      await _pump(
        tester,
        ChatInputBar(
          onSend: (_) {},
          initialText: 'half typed',
          replyTo: _text('original'),
          replySenderLabel: 'You',
          onCancelReply: () => cancelled++,
        ),
      );

      await tester.tap(find.byTooltip('Cancel reply'));
      await tester.pump();

      expect(cancelled, 1);
      // The real widget rebuilds without `replyTo`, which is what the screen's
      // onCancelReply does; here we only assert the callback fired and the
      // composer's own text is untouched by the cancel.
      expect(find.text('half typed'), findsOneWidget);
    });

    testWidgets('the preview truncates a long original to one line', (
      tester,
    ) async {
      await _pump(
        tester,
        ChatInputBar(
          onSend: (_) {},
          replyTo: _text('w' * 400),
          replySenderLabel: 'Project Support',
          onCancelReply: () {},
        ),
      );

      final texts = tester.widgetList<Text>(find.byType(Text));
      final preview = texts.firstWhere((t) => (t.data ?? '').startsWith('w'));
      expect((preview.data ?? '').length, kChatReplyPreviewMaxChars);
      expect(preview.maxLines, 1);
      expect(preview.overflow, TextOverflow.ellipsis);
    });

    testWidgets('a reply to a photo previews as "Photo", not an empty strip', (
      tester,
    ) async {
      final photo = ChatMessage(
        id: 'm1',
        senderUid: 'u2',
        senderRole: 'owner',
        type: ChatMessageType.image,
        text: '',
        createdAt: DateTime(2026),
        media: const ChatMediaRef(
          fileId: 'f',
          fileName: 'a.jpg',
          mime: 'image/jpeg',
          size: 10,
        ),
      );

      await _pump(
        tester,
        ChatInputBar(
          onSend: (_) {},
          replyTo: photo,
          replySenderLabel: 'Project Support',
          onCancelReply: () {},
        ),
      );

      expect(find.text('Photo'), findsOneWidget);
    });

    testWidgets('the strip is hidden while recording', (tester) async {
      await _pump(
        tester,
        ChatInputBar(
          onSend: (_) {},
          isRecording: true,
          recordingMs: 1200,
          replyTo: _text('original'),
          replySenderLabel: 'Project Support',
          onCancelReply: () {},
        ),
      );

      expect(find.byTooltip('Cancel reply'), findsNothing);
      expect(find.text('Recording...'), findsOneWidget);
    });
  });

  group('existing composer behaviour is preserved', () {
    testWidgets('multiline input and the character counter still apply', (
      tester,
    ) async {
      await _pump(tester, ChatInputBar(onSend: (_) {}));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.minLines, 1);
      expect(field.maxLines, 5);
      expect(field.maxLength, kChatInputMaxChars);
      expect(field.keyboardType, TextInputType.multiline);
      expect(field.textInputAction, TextInputAction.newline);
    });

    testWidgets('attach, record and send controls all survive', (tester) async {
      await _pump(tester, ChatInputBar(onSend: (_) {}));

      expect(find.byTooltip('Attach'), findsOneWidget);
      expect(find.byTooltip('Record a voice message'), findsOneWidget);
      expect(find.byTooltip('Send'), findsNothing);
    });

    testWidgets('a disabled bar cannot send', (tester) async {
      final sent = <String>[];
      await _pump(
        tester,
        ChatInputBar(
          onSend: sent.add,
          inputEnabled: false,
          initialText: 'draft',
        ),
      );

      final send = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.arrow_upward),
          matching: find.byType(IconButton),
        ),
      );
      expect(send.onPressed, isNull);
      expect(sent, isEmpty);
    });
  });
}
