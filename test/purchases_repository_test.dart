// Unit tests for the purchase model and the pure selection step behind
// My Purchases.
//
// The Firestore QUERY is authorised by the security rules (see the emulator
// suite in tool/rules-test, tests P13/P14). What is tested here is the other
// half of the guarantee: given whatever documents come back, only the caller's
// own COMPLETED purchases are ever turned into rows.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/features/payments/data/purchases_repository.dart';
import 'package:myapp/features/payments/models/purchase.dart';

Purchase _purchase({
  String studentUid = 'student-a',
  String projectId = 'p1',
  String status = Purchase.statusVerified,
  int amountPaise = 49900,
  String? archiveFileId = 'file-1',
  DateTime? verifiedAt,
  DateTime? createdAt,
}) {
  return Purchase.fromMap({
    'studentUid': studentUid,
    'projectId': projectId,
    'sellerUid': 'owner-1',
    'chatId': studentUid,
    'status': status,
    'amountPaise': amountPaise,
    'currency': 'INR',
    'projectTitle': 'Project $projectId',
    'archiveFileId': archiveFileId,
    if (verifiedAt != null) 'verifiedAt': Timestamp.fromDate(verifiedAt),
    if (createdAt != null) 'createdAt': Timestamp.fromDate(createdAt),
  }, id: '${studentUid}__$projectId');
}

void main() {
  group('Purchase.fromMap', () {
    test('parses a verified record', () {
      final p = _purchase(
        verifiedAt: DateTime(2026, 5, 12),
        createdAt: DateTime(2026, 5, 11),
      );

      expect(p.studentUid, 'student-a');
      expect(p.projectId, 'p1');
      expect(p.status, Purchase.statusVerified);
      expect(p.isVerified, isTrue);
      expect(p.currency, 'INR');
      expect(p.hasArchive, isTrue);
      expect(p.verifiedAt, DateTime(2026, 5, 12));
    });

    test('converts paise to whole rupees', () {
      expect(_purchase(amountPaise: 49900).amountRupees, 499);
      expect(_purchase(amountPaise: 1).amountRupees, 0);
    });

    test('purchasedAt prefers verifiedAt, then createdAt', () {
      expect(
        _purchase(
          verifiedAt: DateTime(2026, 5, 12),
          createdAt: DateTime(2026, 5, 11),
        ).purchasedAt,
        DateTime(2026, 5, 12),
      );
      expect(
        _purchase(createdAt: DateTime(2026, 5, 11)).purchasedAt,
        DateTime(2026, 5, 11),
      );
    });

    test('hasArchive is false when the archive field is missing or blank', () {
      expect(_purchase(archiveFileId: null).hasArchive, isFalse);
      expect(_purchase(archiveFileId: '').hasArchive, isFalse);
    });

    test('a malformed document degrades instead of throwing', () {
      // Everything wrong that a hand-edit could produce at once.
      final p = Purchase.fromMap({
        'studentUid': 42,
        'amountPaise': 'nope',
        'verifiedAt': 'yesterday',
      });

      expect(p.studentUid, '');
      expect(p.projectId, '');
      expect(p.status, '');
      expect(p.amountPaise, 0);
      expect(p.currency, 'INR');
      expect(p.verifiedAt, isNull);
      expect(p.isVerified, isFalse);
      expect(p.purchasedAt, DateTime.fromMillisecondsSinceEpoch(0));
    });

    test('non-verified statuses are not verified', () {
      expect(_purchase(status: Purchase.statusPending).isVerified, isFalse);
      expect(_purchase(status: Purchase.statusFailed).isVerified, isFalse);
      expect(_purchase(status: Purchase.statusCancelled).isVerified, isFalse);
    });
  });

  group('PurchasesRepository.selectVerifiedForStudent', () {
    test('keeps only this student\'s verified purchases', () {
      final selected = PurchasesRepository.selectVerifiedForStudent('student-a', [
        _purchase(projectId: 'p1'),
        _purchase(projectId: 'p2', status: Purchase.statusPending),
        _purchase(projectId: 'p3', status: Purchase.statusFailed),
        _purchase(projectId: 'p4', studentUid: 'student-b'),
      ]);

      expect(selected.map((p) => p.projectId), ['p1']);
    });

    test('a failed or pending purchase never becomes a completed row', () {
      final selected = PurchasesRepository.selectVerifiedForStudent('student-a', [
        _purchase(projectId: 'p1', status: Purchase.statusPending),
        _purchase(projectId: 'p2', status: Purchase.statusFailed),
        _purchase(projectId: 'p3', status: Purchase.statusCancelled),
      ]);

      expect(selected, isEmpty);
    });

    test('student A never sees student B\'s purchases', () {
      final selected = PurchasesRepository.selectVerifiedForStudent('student-a', [
        _purchase(studentUid: 'student-b', projectId: 'b1'),
        _purchase(studentUid: 'student-b', projectId: 'b2'),
      ]);

      expect(selected, isEmpty);
    });

    test('sorts newest first by the displayed timestamp', () {
      final selected = PurchasesRepository.selectVerifiedForStudent('student-a', [
        _purchase(projectId: 'old', verifiedAt: DateTime(2026, 1, 1)),
        _purchase(projectId: 'new', verifiedAt: DateTime(2026, 6, 1)),
        _purchase(projectId: 'mid', verifiedAt: DateTime(2026, 3, 1)),
      ]);

      expect(selected.map((p) => p.projectId), ['new', 'mid', 'old']);
    });
  });
}
