import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/core/theme/app_theme.dart';
import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/presentation/widgets/file_message_bubble.dart';
import 'package:myapp/features/chat/presentation/widgets/media_palette.dart';
import 'package:myapp/features/chat/presentation/widgets/video_message_bubble.dart';
import 'package:myapp/features/chat/presentation/widgets/voice_message_bubble.dart';

/// Wraps a bubble in the same `_Bubble` chrome the real chat uses, so the
/// contrast these tests assert is the contrast a user actually sees.
Widget _inBubble({required bool isMine, required Widget child}) {
  const radius = Radius.circular(18);
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: Container(
        color: AppTheme.background,
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        padding: const EdgeInsets.all(16),
        child: Container(
          padding: EdgeInsets.zero,
          decoration: BoxDecoration(
            color: isMine ? AppTheme.primary : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: radius,
              topRight: radius,
              bottomLeft: isMine ? radius : const Radius.circular(4),
              bottomRight: isMine ? const Radius.circular(4) : radius,
            ),
            border: isMine ? null : Border.all(color: const Color(0xFFE5E3F0)),
          ),
          child: child,
        ),
      ),
    ),
  );
}

ChatMessage _message({
  required ChatMessageType type,
  ChatMediaRef? media,
  PendingState? pending,
  double? progress,
  String? pendingName,
}) {
  return ChatMessage(
    id: 'm1',
    senderUid: 'u1',
    senderRole: 'student',
    type: type,
    text: '',
    createdAt: DateTime(2026, 1, 1),
    media: media,
    pending: pending,
    uploadProgress: progress,
    retryPayload: pendingName == null
        ? null
        : PendingMedia(source: '', fileName: pendingName),
  );
}

const _media = ChatMediaRef(
  fileId: 'f1',
  fileName: 'index-1.zip',
  mime: 'application/zip',
  size: 20 * 1024 * 1024,
);

void main() {
  group('MediaPalette', () {
    test('the two sides resolve to genuinely different colours', () {
      final mine = MediaPalette.forMine(true);
      final theirs = MediaPalette.forMine(false);

      // If these ever collapsed, every contrast bug would return silently.
      expect(mine.foreground, isNot(theirs.foreground));
      expect(mine.muted, isNot(theirs.muted));
      expect(mine.onSurface, isNot(theirs.onSurface));
    });

    test('sent bubbles get light-on-dark, received dark-on-light', () {
      expect(MediaPalette.forMine(true).foreground, Colors.white);
      expect(MediaPalette.forMine(false).foreground, AppTheme.textPrimary);
    });
  });

  group('file attachment bubble', () {
    testWidgets('shows the filename and a human file size', (tester) async {
      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: FileMessageBubble(
            chatId: 'chat',
            message: _message(type: ChatMessageType.file, media: _media),
            isMine: true,
          ),
        ),
      );

      expect(find.text('index-1.zip'), findsOneWidget);
      expect(find.text('20 MB'), findsOneWidget);
    });

    testWidgets('reads clearly on the purple sent bubble', (tester) async {
      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: FileMessageBubble(
            chatId: 'chat',
            message: _message(type: ChatMessageType.file, media: _media),
            isMine: true,
          ),
        ),
      );

      final style = tester.widget<Text>(find.text('index-1.zip')).style;
      expect(style?.color, Colors.white);
    });

    testWidgets('reads clearly on the white received bubble', (tester) async {
      await tester.pumpWidget(
        _inBubble(
          isMine: false,
          child: FileMessageBubble(
            chatId: 'chat',
            message: _message(type: ChatMessageType.file, media: _media),
            isMine: false,
          ),
        ),
      );

      final style = tester.widget<Text>(find.text('index-1.zip')).style;
      expect(style?.color, AppTheme.textPrimary);
      expect(style?.color, isNot(Colors.white));
    });

    testWidgets('offers a Download action on a received file', (tester) async {
      await tester.pumpWidget(
        _inBubble(
          isMine: false,
          child: FileMessageBubble(
            chatId: 'chat',
            message: _message(type: ChatMessageType.file, media: _media),
            isMine: false,
          ),
        ),
      );

      expect(find.byIcon(Icons.download), findsOneWidget);
    });

    testWidgets('a long filename truncates without overflowing', (
      tester,
    ) async {
      const long =
          'a-very-long-project-archive-name-that-should-not-push-the-buttons-off.zip';

      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: FileMessageBubble(
            chatId: 'chat',
            message: _message(
              type: ChatMessageType.file,
              media: ChatMediaRef(
                fileId: 'f2',
                fileName: long,
                mime: 'application/zip',
                size: 1024 * 1024,
              ),
            ),
            isMine: true,
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      // Two lines are allowed, so the name is still partly readable.
      final text = tester.widget<Text>(find.byType(Text).first);
      expect(text.maxLines, 2);
      expect(find.byIcon(Icons.download), findsOneWidget);
    });

    testWidgets('a failed upload shows Retry', (tester) async {
      bool retried = false;
      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: FileMessageBubble(
            chatId: 'chat',
            message: _message(
              type: ChatMessageType.file,
              media: _media,
              pending: PendingState.failed,
            ),
            isMine: true,
            failed: true,
            onRetry: () => retried = true,
          ),
        ),
      );

      expect(find.text('File could not be uploaded'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh));
      expect(retried, isTrue);
    });

    testWidgets('an in-flight upload shows progress and keeps the name', (
      tester,
    ) async {
      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: FileMessageBubble(
            chatId: 'chat',
            message: _message(
              type: ChatMessageType.file,
              pending: PendingState.sending,
              progress: 0.4,
              pendingName: 'report.pdf',
            ),
            isMine: true,
            progress: 0.4,
          ),
        ),
      );

      expect(find.text('report.pdf'), findsOneWidget);
      expect(find.text('Uploading…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });
  });

  group('video bubble', () {
    testWidgets(
      'renders immediately while the upload runs, with no media yet',
      (tester) async {
        // The regression this guards: a pending video has no ChatMediaRef, and
        // the bubble used to disappear entirely.
        await tester.pumpWidget(
          _inBubble(
            isMine: true,
            child: VideoMessageBubble(
              chatId: 'chat',
              message: _message(
                type: ChatMessageType.video,
                pending: PendingState.sending,
                progress: 0,
              ),
              isMine: true,
              progress: 0,
            ),
          ),
        );

        expect(find.byType(VideoMessageBubble), findsOneWidget);
        expect(find.textContaining('Uploading video'), findsOneWidget);
        // Indeterminate at 0 rather than a fake 0%.
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(bar.value, isNull);
      },
    );

    testWidgets('shows an accurate percentage once bytes are flowing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: VideoMessageBubble(
            chatId: 'chat',
            message: _message(
              type: ChatMessageType.video,
              pending: PendingState.sending,
              progress: 0.62,
            ),
            isMine: true,
            progress: 0.62,
          ),
        ),
      );

      expect(find.text('Uploading video… 62%'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(0.62, 0.001));
    });

    testWidgets('a finished video shows the play affordance and no progress', (
      tester,
    ) async {
      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: VideoMessageBubble(
            chatId: 'chat',
            message: _message(
              type: ChatMessageType.video,
              media: const ChatMediaRef(
                fileId: 'v1',
                fileName: 'clip.mp4',
                mime: 'video/mp4',
                size: 5 * 1024 * 1024,
                durationMs: 42000,
              ),
            ),
            isMine: true,
          ),
        ),
      );

      expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      // Duration and size share one Text, so match inside it.
      // `formatBytes` keeps one decimal under 10 MB, so 5 MiB renders "5.0 MB".
      expect(find.textContaining('5.0 MB'), findsOneWidget);
      expect(find.textContaining('0:42'), findsOneWidget);
    });

    testWidgets('a failed video upload exposes Retry', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _inBubble(
          isMine: false,
          child: VideoMessageBubble(
            chatId: 'chat',
            message: _message(type: ChatMessageType.video),
            isMine: false,
            failed: true,
            onRetry: () => tapped = true,
          ),
        ),
      );

      expect(find.text('Video could not be uploaded'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh));
      expect(tapped, isTrue);
    });
  });

  group('voice bubble', () {
    testWidgets('renders for both sides with a play control', (tester) async {
      for (final mine in [true, false]) {
        await tester.pumpWidget(
          _inBubble(
            isMine: mine,
            child: VoiceMessageBubble(
              chatId: 'chat',
              message: _message(
                type: ChatMessageType.voice,
                media: const ChatMediaRef(
                  fileId: 'a1',
                  fileName: 'voice.m4a',
                  mime: 'audio/mp4',
                  size: 24000,
                  durationMs: 7500,
                ),
              ),
              isMine: mine,
            ),
          ),
        );

        expect(tester.takeException(), isNull, reason: 'isMine=$mine');
        expect(find.byIcon(Icons.play_arrow), findsOneWidget);
        // Total duration comes from the recorder, so it is visible immediately.
        expect(find.text('0:07'), findsOneWidget);
      }
    });

    testWidgets('the failed tile is legible on the white received bubble', (
      tester,
    ) async {
      // It used to hardcode white text, which vanished on a white bubble.
      await tester.pumpWidget(
        _inBubble(
          isMine: false,
          child: VoiceMessageBubble(
            chatId: 'chat',
            message: _message(type: ChatMessageType.voice),
            isMine: false,
            failed: true,
          ),
        ),
      );

      final style = tester
          .widget<Text>(find.text('Voice message could not be sent'))
          .style;
      expect(style?.color, AppTheme.textPrimary);
      expect(style?.color, isNot(Colors.white));
    });

    testWidgets('a failed voice note can be retried', (tester) async {
      var retried = false;
      await tester.pumpWidget(
        _inBubble(
          isMine: true,
          child: VoiceMessageBubble(
            chatId: 'chat',
            message: _message(type: ChatMessageType.voice),
            isMine: true,
            failed: true,
            onRetry: () => retried = true,
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.refresh));
      expect(retried, isTrue);
    });

    testWidgets(
      'an in-flight upload shows a spinner instead of a play button',
      (tester) async {
        await tester.pumpWidget(
          _inBubble(
            isMine: true,
            child: VoiceMessageBubble(
              chatId: 'chat',
              message: _message(
                type: ChatMessageType.voice,
                pending: PendingState.sending,
                progress: 0,
              ),
              isMine: true,
              progress: 0,
            ),
          ),
        );

        expect(find.byType(CircularProgressIndicator), findsWidgets);
        expect(find.byIcon(Icons.play_arrow), findsNothing);
      },
    );
  });

  group('fileTypeStyle', () {
    test('maps the archive and document types the app allows', () {
      for (final name in [
        'a.zip',
        'b.rar',
        'c.7z',
        'd.pdf',
        'e.docx',
        'f.pptx',
        'g.xlsx',
        'h.txt',
      ]) {
        expect(fileTypeStyle(name).icon, isNotNull, reason: name);
      }
    });

    test('an unknown extension still gets an icon', () {
      expect(fileTypeStyle('mystery.xyz').icon, isNotNull);
    });
  });
}
