import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/core/theme/app_theme.dart';
import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/presentation/widgets/message_bubble.dart';

ChatMessage _pendingVideo({required double? progress}) {
  return ChatMessage(
    // A negative temporary id, exactly what the chat screen allocates for an
    // optimistic row.
    id: '-1',
    senderUid: 'me',
    senderRole: 'student',
    type: ChatMessageType.video,
    text: '',
    createdAt: DateTime(2026, 1, 1),
    pending: PendingState.sending,
    uploadProgress: progress,
  );
}

ChatMessage _storedVideo() {
  return ChatMessage(
    id: 'server-id',
    senderUid: 'me',
    senderRole: 'student',
    type: ChatMessageType.video,
    text: '',
    createdAt: DateTime(2026, 1, 1),
    media: const ChatMediaRef(
      fileId: 'v1',
      fileName: 'clip.mp4',
      mime: 'video/mp4',
      size: 3 * 1024 * 1024,
      durationMs: 30000,
    ),
  );
}

Widget _app(ChatMessage message) {
  return MaterialApp(
    home: Scaffold(
      backgroundColor: AppTheme.background,
      body: MessageBubble(
        message: message,
        isMine: true,
        otherName: 'Student',
        chatId: 'chat-1',
        mySenderRole: 'student',
      ),
    ),
  );
}

void main() {
  group('pending media reaches the message list', () {
    testWidgets('a video being uploaded renders a bubble straight away', (
      tester,
    ) async {
      // THE regression: a ChatMediaRef only exists after Telegram accepts the
      // bytes, so the old `media == null` guard hid every optimistic bubble and
      // sending a video looked like it did nothing at all.
      await tester.pumpWidget(_app(_pendingVideo(progress: 0)));

      expect(find.byType(MessageBubble), findsOneWidget);
      expect(find.textContaining('Uploading video'), findsOneWidget);
    });

    testWidgets('progress advances through the same bubble', (tester) async {
      // The chat screen always seeds an upload at 0, so "sending" is never
      // rendered without a number; 0 is the indeterminate case.
      await tester.pumpWidget(_app(_pendingVideo(progress: 0)));
      expect(find.text('Uploading video…'), findsOneWidget);

      await tester.pumpWidget(_app(_pendingVideo(progress: 0.5)));
      expect(find.text('Uploading video… 50%'), findsOneWidget);
    });

    testWidgets('a pending image shows its local preview', (tester) async {
      // A real 1x1 PNG: `Image.memory` throws on bytes that cannot be decoded,
      // and this test is about the widget being present, not about decoding.
      const onePixelPng = <int>[
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x48,
        0x44,
        0x52,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x01,
        0x08,
        0x06,
        0x00,
        0x00,
        0x00,
        0x1F,
        0x15,
        0xC4,
        0x89,
        0x00,
        0x00,
        0x00,
        0x0A,
        0x49,
        0x44,
        0x41,
        0x54,
        0x78,
        0x9C,
        0x63,
        0x00,
        0x01,
        0x00,
        0x00,
        0x05,
        0x00,
        0x01,
        0x0D,
        0x0A,
        0x2D,
        0xB4,
        0x00,
        0x00,
        0x00,
        0x00,
        0x49,
        0x45,
        0x4E,
        0x44,
        0xAE,
        0x42,
        0x60,
        0x82,
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: '-2',
                senderUid: 'me',
                senderRole: 'student',
                type: ChatMessageType.image,
                text: '',
                createdAt: DateTime(2026, 1, 1),
                pending: PendingState.sending,
                uploadProgress: 0,
                localPreview: onePixelPng,
              ),
              isMine: true,
              otherName: 'Student',
              chatId: 'chat-1',
            ),
          ),
        ),
      );

      expect(find.byType(Image), findsWidgets);
    });

    testWidgets('a pending file with no media yet is not treated as failed', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: '-3',
                senderUid: 'me',
                senderRole: 'student',
                type: ChatMessageType.file,
                text: '',
                createdAt: DateTime(2026, 1, 1),
                pending: PendingState.sending,
                uploadProgress: 0.2,
                retryPayload: const PendingMedia(
                  source: '',
                  fileName: 'source-code.zip',
                ),
              ),
              isMine: true,
              otherName: 'Student',
              chatId: 'chat-1',
            ),
          ),
        ),
      );

      expect(find.text('source-code.zip'), findsOneWidget);
      expect(find.text('Uploading…'), findsOneWidget);
      expect(find.text('File could not be uploaded'), findsNothing);
    });
  });

  group('reconciliation', () {
    testWidgets(
      'the stored message replaces the pending one with no duplicate',
      (tester) async {
        // The chat screen removes the optimistic row when its Firestore write
        // lands, so exactly one bubble is ever on screen for one video.
        await tester.pumpWidget(_app(_pendingVideo(progress: 1)));

        await tester.pumpWidget(_app(_storedVideo()));
        await tester.pumpAndSettle();

        expect(find.byType(MessageBubble), findsOneWidget);
        expect(find.textContaining('Uploading video'), findsNothing);
        expect(find.textContaining('3.0 MB'), findsOneWidget);
      },
    );
  });

  group('failure path', () {
    testWidgets('a failed upload exposes Retry and Cancel', (tester) async {
      var retried = false;
      var cancelled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: '-4',
                senderUid: 'me',
                senderRole: 'student',
                type: ChatMessageType.video,
                text: '',
                createdAt: DateTime(2026, 1, 1),
                pending: PendingState.failed,
                uploadProgress: 1,
              ),
              isMine: true,
              otherName: 'Student',
              chatId: 'chat-1',
              onRetry: () => retried = true,
              onCancel: () => cancelled = true,
            ),
          ),
        ),
      );

      expect(find.text('Video could not be uploaded'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.tap(find.byIcon(Icons.close));
      expect(retried, isTrue);
      expect(cancelled, isTrue);
    });
  });

  group('non-media messages are untouched', () {
    testWidgets('a plain text message still renders its text', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 't1',
                senderUid: 'me',
                senderRole: 'student',
                type: ChatMessageType.text,
                text: 'hello there',
                createdAt: DateTime(2026, 1, 1),
              ),
              isMine: true,
              otherName: 'Student',
              chatId: 'chat-1',
            ),
          ),
        ),
      );

      expect(find.text('hello there'), findsOneWidget);
    });

    testWidgets('a text message with no media reference is not blanked', (
      tester,
    ) async {
      // Guards the new `isOptimistic` branch from swallowing ordinary messages.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 't2',
                senderUid: 'me',
                senderRole: 'student',
                type: ChatMessageType.text,
                text: 'still here',
                createdAt: DateTime(2026, 1, 1),
              ),
              isMine: true,
              otherName: 'Student',
              chatId: 'chat-1',
            ),
          ),
        ),
      );

      expect(find.text('still here'), findsOneWidget);
    });
  });
}
