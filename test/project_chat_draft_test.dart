// Guards on the Buy -> Chat flow that originally auto-sent a message.
//
// `openProjectChat` is a plain top-level function, so it can be exercised for
// its SIDE-EFFECT CONTRACT even without booting Firebase: the body is extracted
// with balanced-brace scanning (not a fragile substring search across the whole
// file) and checked for anything that could write.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/chat/models/chat_message.dart';
import 'package:myapp/features/chat/presentation/screens/chat_screen.dart';
import 'package:myapp/features/collection/models/project.dart';

Project _project({String title = 'Solar Panel System'}) {
  // The plain constructor touches no Firebase API, unlike fromFirestore.
  return Project(
    id: 'p1',
    title: title,
    shortDescription: '',
    description: '',
    category: 'Engineering',
    projectType: 'Mini project',
    price: 999,
    websiteUrl: '',
    features: const [],
    technologies: const [],
    images: const [],
    demoVideo: null,
    available: true,
    published: true,
    isOwner: false,
    createdBy: 'owner-uid',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

/// Body of the top-level function whose signature starts with [signature],
/// found by counting braces rather than guessing where it ends.
String _functionBody(String source, String signature) {
  final start = source.indexOf(signature);
  if (start < 0) fail('$signature is no longer defined');

  // Skip the parameter list first. Its `{\n  ...\n}` named-parameter braces
  // would otherwise be mistaken for the function body.
  var i = start;
  var parens = 0;
  var seenParams = false;
  while (i < source.length) {
    final c = source[i];
    if (c == '(') {
      parens++;
      seenParams = true;
    } else if (c == ')') {
      parens--;
      if (seenParams && parens == 0) break;
    }
    i++;
  }

  final open = source.indexOf('{', i);
  if (open < 0) fail('$signature has no body');

  var depth = 0;
  for (var i = open; i < source.length; i++) {
    final c = source[i];
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) return source.substring(open + 1, i);
    }
  }
  fail('$signature is never closed');
}

/// Removes Dart comments so a guard can inspect executable code rather than
/// documentation. Without this, a comment that merely mentions a token (for
/// example, an explanatory comment saying "live Firestore subscription") is
/// mistaken for a real write. String literals and their escapes are honored, so
/// a `//` inside a string is never treated as the start of a comment.
String _stripComments(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];

    // String literal: copy it verbatim, honoring escapes and triple quotes.
    if (c == "'" || c == '"') {
      final quote = c;
      final triple =
          i + 2 < source.length &&
          source[i + 1] == quote &&
          source[i + 2] == quote;
      final delimiter = triple ? quote * 3 : quote;
      out.write(delimiter);
      i += delimiter.length;
      while (i < source.length) {
        if (source[i] == '\\' && i + 1 < source.length) {
          out.write(source.substring(i, i + 2));
          i += 2;
          continue;
        }
        if (source.startsWith(delimiter, i)) {
          out.write(delimiter);
          i += delimiter.length;
          break;
        }
        out.write(source[i]);
        i++;
      }
      continue;
    }

    // Block comment: drop it.
    if (c == '/' && i + 1 < source.length && source[i + 1] == '*') {
      i += 2;
      while (i + 1 < source.length &&
          !(source[i] == '*' && source[i + 1] == '/')) {
        i++;
      }
      i += 2;
      continue;
    }

    // Line comment: drop it.
    if (c == '/' && i + 1 < source.length && source[i + 1] == '/') {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
      continue;
    }

    out.write(c);
    i++;
  }
  return out.toString();
}

void main() {
  group('draft wording is preserved', () {
    test('the Buy intent still reads as before', () {
      expect(
        projectIntentText(ProjectChatIntent.buy, _project()),
        'Hi, I want this project: Solar Panel System.',
      );
    });

    test('the Message intent restores the original interest wording', () {
      final text = projectIntentText(ProjectChatIntent.message, _project());
      expect(text, "Hi, I'm interested in the Solar Panel System project.");
      expect(text, contains("I'm interested in"));
    });

    test('the new runHelp intent asks about running the project', () {
      final text = projectIntentText(ProjectChatIntent.runHelp, _project());
      expect(text, 'Hi, I need help running Solar Panel System.');
      expect(text, isNot(contains("I'm interested in")));
    });

    test('each intent produces its own wording', () {
      final project = _project();
      expect(
        projectIntentText(ProjectChatIntent.buy, project),
        isNot(projectIntentText(ProjectChatIntent.message, project)),
      );
      expect(
        projectIntentText(ProjectChatIntent.runHelp, project),
        isNot(projectIntentText(ProjectChatIntent.message, project)),
      );
      expect(
        projectIntentText(ProjectChatIntent.buy, project),
        isNot(projectIntentText(ProjectChatIntent.runHelp, project)),
      );
    });

    test('each intent produces its own wording', () {
      final project = _project();
      expect(
        projectIntentText(ProjectChatIntent.buy, project),
        isNot(projectIntentText(ProjectChatIntent.message, project)),
      );
    });
  });

  group('opening a chat performs no writes', () {
    // The bug: this function used to `unawaited(_announceProject(...))`, which
    // posted a project card and fired two notifications as soon as a Buy button
    // was tapped. Any of the tokens below means the write is back.
    const forbidden = [
      'sendProject',
      'sendText',
      'sendMedia',
      'ChatActions',
      'chatActionsProvider',
      'chatRepositoryProvider',
      'unawaited',
      'batch',
      'Firestore',
      'notifyPush',
      'sendPushNotification',
    ];

    final source = File(
      'lib/features/chat/presentation/screens/chat_screen.dart',
    ).readAsStringSync();
    final body = _functionBody(source, 'void openProjectChat(');

    test('openProjectChat writes nothing', () {
      // Scan executable code, not comments: documentation is allowed to name
      // the things the guard forbids in code.
      final code = _stripComments(body);
      for (final token in forbidden) {
        expect(
          code,
          isNot(contains(token)),
          reason: 'openProjectChat must not reference $token',
        );
      }
    });

    test('openProjectChat only navigates and toasts', () {
      // Everything the function is still allowed to do.
      expect(body, contains('context.push'));
      expect(body, contains('_toast'));
      expect(body, contains('ProjectChatDraft'));
    });

    test('the draft is carried as route extra, not a send', () {
      expect(body, contains('extra:'));
      expect(body, contains('projectIntentText'));
    });

    test('the old auto-send helper is gone', () {
      expect(source, isNot(contains('_announceProject')));
    });
  });

  group('dead code from the auto-send path was removed', () {
    test('the repository no longer offers the anti-spam lookup', () {
      final repo = File(
        'lib/features/chat/data/chat_repository.dart',
      ).readAsStringSync();
      expect(repo, isNot(contains('hasRecentProjectMessage')));
    });

    test('nothing in lib still calls it', () {
      final offenders = <String>[];
      for (final file in Directory('lib').listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        if (file.readAsStringSync().contains('hasRecentProjectMessage')) {
          offenders.add(file.path);
        }
      }
      expect(offenders, isEmpty);
    });
  });

  group('reply metadata is optional everywhere it is read', () {
    test('a ChatMessage built without a reply is not a reply', () {
      final message = ChatMessage(
        id: 'm1',
        senderUid: 'u1',
        senderRole: 'student',
        type: ChatMessageType.text,
        text: 'plain',
        createdAt: DateTime(2026),
      );
      expect(message.replyTo, isNull);
    });
  });
}
