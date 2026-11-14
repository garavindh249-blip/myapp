// Tests for the local, per-device download record store.
//
// The record is UI STATE ONLY — it decides whether the purchase card offers
// "Download Project" or "Share / Open". It is never proof of payment, and these
// tests pin the two properties that matter for that claim: records are scoped to
// a signed-in uid (one account cannot see another's downloads) and a corrupt or
// missing entry is reported as "no record" rather than throwing.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:myapp/features/payments/data/download_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const store = DownloadStore();

  DownloadRecord recordFor(String projectId, {String path = '/tmp/index.zip'}) {
    return DownloadRecord(
      projectId: projectId,
      path: path,
      fileName: 'index.zip',
      sizeBytes: 12345,
      downloadedAt: DateTime(2026, 5, 1, 12, 30),
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('a written record reads back with every field intact', () async {
    await store.write(uid: 'student-1', record: recordFor('p1'));

    final read = await store.read(uid: 'student-1', projectId: 'p1');

    expect(read, isNotNull);
    expect(read!.projectId, 'p1');
    expect(read.path, '/tmp/index.zip');
    expect(read.fileName, 'index.zip');
    expect(read.sizeBytes, 12345);
    expect(read.downloadedAt, DateTime(2026, 5, 1, 12, 30));
  });

  test('an unknown project has no record', () async {
    expect(await store.read(uid: 'student-1', projectId: 'nope'), isNull);
  });

  test('records are scoped per account', () async {
    await store.write(uid: 'student-1', record: recordFor('p1'));

    expect(await store.read(uid: 'student-2', projectId: 'p1'), isNull);
    expect(await store.read(uid: 'student-1', projectId: 'p1'), isNotNull);
  });

  test('an empty uid never reads or writes (signed-out safety)', () async {
    await store.write(uid: '', record: recordFor('p1'));
    expect(await store.read(uid: '', projectId: 'p1'), isNull);
  });

  test('remove deletes only the targeted project', () async {
    await store.write(uid: 'student-1', record: recordFor('p1'));
    await store.write(uid: 'student-1', record: recordFor('p2'));

    await store.remove(uid: 'student-1', projectId: 'p1');

    expect(await store.read(uid: 'student-1', projectId: 'p1'), isNull);
    expect(await store.read(uid: 'student-1', projectId: 'p2'), isNotNull);
  });

  test('a corrupt entry is treated as no record, not an error', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'download.v1.student-1.p1': 'this is not json',
    });

    expect(await store.read(uid: 'student-1', projectId: 'p1'), isNull);
  });

  test('an entry missing required keys is treated as no record', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'download.v1.student-1.p1': '{"sizeBytes":5}',
    });

    expect(await store.read(uid: 'student-1', projectId: 'p1'), isNull);
  });
}
