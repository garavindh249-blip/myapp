// Tests for the reply metadata carried by a chat message.
//
// These are pure model tests: no Firebase, no widgets. `ChatMessage.fromFirestore`
// needs a `DocumentSnapshot`, which cannot be built without a live Firestore,
// so the parsing cases go through `ChatReplyRef.fromFirestore` directly and the
// `ChatMessage` cases are covered through the constructor and `copyWith`.

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/models/chat_summary.dart';

ChatMessage _message({
  String id = 'm1',
  String text = 'Hello',
  ChatMessageType type = ChatMessageType.text,
  ChatReplyRef? replyTo,
  PendingState? pending,
  ChatMediaRef? media,
  ChatProjectRef? project,
}) {
  return ChatMessage(
    id: id,
    senderUid: 'u1',
    senderRole: 'student',
    type: type,
    text: text,
    createdAt: DateTime(2026),
    replyTo: replyTo,
    pending: pending,
    media: media,
    project: project,
  );
}

void main() {
  group('ChatReplyRef.fromFirestore', () {
    test('parses a well-formed reference', () {
      final ref = ChatReplyRef.fromFirestore({
        'messageId': 'm0',
        'senderUid': 'u2',
        'senderRole': 'owner',
        'preview': 'What is the price?',
        'type': 'text',
      });

      expect(ref.messageId, 'm0');
      expect(ref.senderUid, 'u2');
      expect(ref.senderRole, 'owner');
      expect(ref.preview, 'What is the price?');
      expect(ref.type, 'text');
    });

    test('a message with no reply metadata is simply not a reply', () {
      // The backward-compatibility guarantee: every message written before
      // replies existed has no `replyTo` key and must still load.
      final message = _message();
      expect(message.replyTo, isNull);
    });

    test('a completely empty map degrades instead of throwing', () {
      final ref = ChatReplyRef.fromFirestore({});
      expect(ref.messageId, '');
      expect(ref.senderUid, '');
      expect(ref.senderRole, '');
      expect(ref.preview, '');
      expect(ref.type, '');
    });

    test('wrongly typed fields degrade instead of throwing', () {
      // Hand-edited or hostile data must never crash the chat screen.
      final ref = ChatReplyRef.fromFirestore({
        'messageId': 42,
        'senderUid': <String>['nope'],
        'senderRole': true,
        'preview': {'not': 'a string'},
        'type': 7,
      });

      expect(ref.messageId, '');
      expect(ref.senderUid, '');
      expect(ref.senderRole, '');
      expect(ref.preview, '');
      expect(ref.type, '');
    });

    test('round-trips through toFirestore', () {
      const original = ChatReplyRef(
        messageId: 'm0',
        senderUid: 'u2',
        senderRole: 'owner',
        preview: 'hi',
        type: 'text',
      );
      expect(
        ChatReplyRef.fromFirestore(original.toFirestore()).messageId,
        'm0',
      );
    });
  });

  group('ChatReplyRef.create bounds the preview', () {
    test('collapses newlines so a quote can never grow the bubble', () {
      final ref = ChatReplyRef.create(
        messageId: 'm0',
        senderUid: 'u1',
        senderRole: 'student',
        preview: 'line one\nline two\r\nline three',
        type: 'text',
      );
      expect(ref.preview, 'line one line two line three');
    });

    test('truncates to the cap', () {
      final ref = ChatReplyRef.create(
        messageId: 'm0',
        senderUid: 'u1',
        senderRole: 'student',
        preview: 'x' * 500,
        type: 'text',
      );
      expect(ref.preview.length, kChatReplyPreviewMaxChars);
    });

    test('leaves a short preview untouched', () {
      final ref = ChatReplyRef.create(
        messageId: 'm0',
        senderUid: 'u1',
        senderRole: 'student',
        preview: '  short  ',
        type: 'text',
      );
      expect(ref.preview, 'short');
    });
  });

  group('replyPreviewText', () {
    test('uses the message text for a text message', () {
      expect(
        _message(text: 'Is this ready?').replyPreviewText,
        'Is this ready?',
      );
    });

    test('labels a photo rather than quoting nothing', () {
      final message = _message(
        type: ChatMessageType.image,
        media: const ChatMediaRef(
          fileId: 'f',
          fileName: 'a.jpg',
          mime: 'image/jpeg',
          size: 10,
        ),
      );
      expect(message.replyPreviewText, 'Photo');
    });

    test('labels a voice message', () {
      final message = _message(
        type: ChatMessageType.voice,
        media: const ChatMediaRef(
          fileId: 'f',
          fileName: 'v.ogg',
          mime: 'audio/ogg',
          size: 10,
        ),
      );
      expect(message.replyPreviewText, 'Voice message');
    });

    test('names the project for a project card', () {
      final message = _message(
        type: ChatMessageType.project,
        project: const ChatProjectRef(
          id: 'p1',
          title: 'Solar Panel',
          price: 999,
        ),
      );
      expect(message.replyPreviewText, 'Project: Solar Panel');
    });

    test('is empty when the original had nothing renderable', () {
      expect(
        _message(text: '', type: ChatMessageType.voice).replyPreviewText,
        '',
      );
    });
  });

  group('toReplyRef', () {
    test('stores the document id of a persisted message', () {
      expect(_message(id: 'abc').toReplyRef().messageId, 'abc');
    });

    test('stores an empty id for an optimistic message', () {
      // A pending message has a negative temporary id that means nothing on the
      // server, so persisting it would create a reference that resolves to
      // nothing.
      final ref = _message(
        id: '-1',
        pending: PendingState.sending,
      ).toReplyRef();
      expect(ref.messageId, '');
    });

    test('carries the sender identity and type', () {
      final ref = _message(text: 'hi').toReplyRef();
      expect(ref.senderUid, 'u1');
      expect(ref.senderRole, 'student');
      expect(ref.type, 'text');
      expect(ref.preview, 'hi');
    });

    test('the stored preview is clamped', () {
      final ref = _message(text: 'y' * 400).toReplyRef();
      expect(ref.preview.length, kChatReplyPreviewMaxChars);
    });
  });

  group('copyWith preserves and clears the reply', () {
    test('keeps the reply when changing an unrelated field', () {
      final message = _message(replyTo: _message(id: 'm0').toReplyRef());
      final failed = message.copyWith(pending: PendingState.failed);
      // This is what makes a failed REPLY retryable as a reply.
      expect(failed.pending, PendingState.failed);
      expect(failed.replyTo, isNotNull);
      expect(failed.replyTo!.messageId, 'm0');
    });

    test('replaces the reply', () {
      final message = _message(replyTo: _message(id: 'a').toReplyRef());
      final updated = message.copyWith(replyTo: _message(id: 'b').toReplyRef());
      expect(updated.replyTo!.messageId, 'b');
    });

    test('clearReplyTo actually removes it', () {
      // Without the explicit flag, copyWith could only ever replace a value.
      final message = _message(replyTo: _message(id: 'a').toReplyRef());
      expect(message.copyWith(clearReplyTo: true).replyTo, isNull);
    });

    test('an ordinary message stays an ordinary message', () {
      expect(_message().copyWith(pending: PendingState.failed).replyTo, isNull);
    });
  });
}
