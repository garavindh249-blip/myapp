// Tests for the Step 9 account-erasure copy contract and account deletion
// regression behaviour.
//
// `MyApp` cannot be pumped here: its constructor's tree needs a live
// Firebase.initializeApp, so any widget test that builds the whole app fails in
// CI for reasons unrelated to the code under test.

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/account/data/account_deletion_service.dart';

void main() {
  group('account deletion disclosure', () {
    test('the removal list is specific enough to be a real promise', () {
      expect(kAccountDeletionRemoves, isNotEmpty);
      expect(kAccountDeletionRemoves.length, greaterThanOrEqualTo(6));

      // The four data classes Play cares about must each be named, otherwise
      // the dialog is making a claim it does not keep.
      final joined = kAccountDeletionRemoves.join(' ').toLowerCase();
      expect(joined, contains('profile'));
      expect(joined, contains('request'));
      expect(joined, contains('conversation'));
      expect(joined, contains('saved'));
    });

    test('the retention list is disclosed, not hidden', () {
      expect(kAccountDeletionKeeps, isNotEmpty);

      final joined = kAccountDeletionKeeps.join(' ').toLowerCase();
      // These two are the honest exceptions; a user must see them BEFORE
      // confirming, not discover them afterwards.
      expect(joined, contains('7 days'));
      expect(joined, contains('owner'));
    });

    test('no removal promise promises a restore', () {
      for (final item in kAccountDeletionRemoves) {
        expect(item.toLowerCase(), isNot(contains('restore')));
        expect(item.toLowerCase(), isNot(contains('recover')));
      }
    });
  });

  group('DeletionReport', () {
    final clean = DeletionStep(label: 'your requests', count: 2, ok: true);
    final failed = DeletionStep(label: 'your messages', count: 0, ok: false);

    test('a fully clean report says so without hedging', () {
      final report = DeletionReport(steps: [clean], firebaseUserDeleted: true);
      expect(report.firestoreClean, isTrue);
      expect(report.summary, contains('deleted'));
    });

    test('a partial failure names the step and still tells the truth', () {
      final report = DeletionReport(
        steps: [clean, failed],
        firebaseUserDeleted: true,
      );
      expect(report.firestoreClean, isFalse);
      // Must name the failed step — otherwise the user cannot report it.
      expect(report.summary, contains('your messages'));
      expect(report.summary, contains('still deleted'));
    });

    test('a fatal error is surfaced verbatim', () {
      final report = DeletionReport(
        steps: [clean],
        firebaseUserDeleted: false,
        fatalError: 'Your sign-in session expired.',
      );
      expect(report.firestoreClean, isTrue);
      expect(report.summary, 'Your sign-in session expired.');
    });
  });

  group('account deletion chat message regression', () {
    late FakeFirebaseFirestore firestore;
    late AccountDeletionService service;
    const uid = 'student-1';
    const ownerUid = 'owner-1';

    setUp(() {
      firestore = FakeFirebaseFirestore();
      service = AccountDeletionService(firestore: firestore);
    });

    Future<void> seedMessages(
      List<Map<String, dynamic>> messages, {
      String chatUid = uid,
    }) async {
      final col = firestore
          .collection('chats')
          .doc(chatUid)
          .collection('messages');
      for (var i = 0; i < messages.length; i++) {
        final id = 'm${i.toString().padLeft(5, '0')}';
        await col.doc(id).set(messages[i]);
      }
    }

    test('zero chat messages completes cleanly', () async {
      final step = await service.deleteChatMessages(uid);

      expect(step.ok, isTrue);
      expect(step.count, 0);
      expect(step.label, 'your messages');
    });

    test('one chat message sent by student is deleted', () async {
      await seedMessages([
        {'senderUid': uid, 'text': 'hi'},
      ]);

      final step = await service.deleteChatMessages(uid);

      expect(step.ok, isTrue);
      expect(step.count, 1);
      final remaining = await firestore
          .collection('chats')
          .doc(uid)
          .collection('messages')
          .get();
      expect(remaining.docs, isEmpty);
    });

    test('more messages than one pagination batch are all deleted', () async {
      final messages = List.generate(
        450,
        (i) => {'senderUid': uid, 'text': 'msg $i'},
      );
      await seedMessages(messages);

      final step = await service.deleteChatMessages(uid);

      expect(step.ok, isTrue);
      expect(step.count, 450);
      final remaining = await firestore
          .collection('chats')
          .doc(uid)
          .collection('messages')
          .get();
      expect(remaining.docs, isEmpty);
    });

    test(
      'only retained owner messages do not cause an infinite loop',
      () async {
        final messages = List.generate(
          450,
          (i) => {'senderUid': ownerUid, 'text': 'owner $i'},
        );
        await seedMessages(messages);

        final step = await service.deleteChatMessages(uid);

        expect(step.ok, isTrue);
        expect(step.count, 0);
        final remaining = await firestore
            .collection('chats')
            .doc(uid)
            .collection('messages')
            .get();
        expect(remaining.docs.length, 450);
      },
    );

    test('mixed sender messages delete only student messages', () async {
      await seedMessages([
        {'senderUid': uid, 'text': 'student 1'},
        {'senderUid': ownerUid, 'text': 'owner 1'},
        {'senderUid': uid, 'text': 'student 2'},
        {'senderUid': ownerUid, 'text': 'owner 2'},
        {'senderUid': uid, 'text': 'student 3'},
      ]);

      final step = await service.deleteChatMessages(uid);

      expect(step.ok, isTrue);
      expect(step.count, 3);
      final remaining = await firestore
          .collection('chats')
          .doc(uid)
          .collection('messages')
          .get();
      expect(remaining.docs.length, 2);
      expect(
        remaining.docs.every((d) => d.data()['senderUid'] == ownerUid),
        isTrue,
      );
    });

    test(
      'large chat history completes with pagination and retention',
      () async {
        final messages = <Map<String, dynamic>>[];
        for (var i = 0; i < 900; i++) {
          messages.add({
            'senderUid': i.isEven ? uid : ownerUid,
            'text': 'msg $i',
          });
        }
        await seedMessages(messages);

        final step = await service.deleteChatMessages(uid);

        expect(step.ok, isTrue);
        expect(step.count, 450);
        final remaining = await firestore
            .collection('chats')
            .doc(uid)
            .collection('messages')
            .get();
        expect(remaining.docs.length, 450);
        expect(
          remaining.docs.every((d) => d.data()['senderUid'] == ownerUid),
          isTrue,
        );
      },
    );
  });
}
