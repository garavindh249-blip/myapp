import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A record of a project archive THIS DEVICE has saved.
///
/// WHAT THIS IS
///
///   Local, per-device UI state. It answers one question only: "has this device
///   already saved project X, and where?" — so the purchase card can stop
///   offering "Download Project" and offer Share/Open instead, across chat
///   navigation and app restarts.
///
/// WHAT THIS IS NOT
///
///   It is NOT proof of payment and must never be treated as one. A user who
///   edited this record could at most make a button appear; the actual download
///   is still authorised by the backend (`project-download` checks the verified
///   purchase), and the "is this unlocked" decision is always the server-side
///   `purchase-status` call. Nothing here is ever sent to the server.
@immutable
class DownloadRecord {
  final String projectId;

  /// Absolute path to the canonical app-private `index.zip`. This is what
  /// Share and Open use, because it is a real file the app always controls.
  final String path;

  /// File name as saved, normally `index.zip`.
  final String fileName;

  final int sizeBytes;
  final DateTime downloadedAt;

  DownloadRecord({
    required this.projectId,
    required this.path,
    required this.fileName,
    required this.sizeBytes,
    required this.downloadedAt,
  });

  Map<String, dynamic> toJson() => {
    'projectId': projectId,
    'path': path,
    'fileName': fileName,
    'sizeBytes': sizeBytes,
    'downloadedAt': downloadedAt.toIso8601String(),
  };

  static DownloadRecord? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final projectId = json['projectId'];
    final path = json['path'];
    if (projectId is! String || path is! String) return null;
    final downloadedAt =
        DateTime.tryParse(json['downloadedAt'] as String? ?? '') ??
        DateTime.now();
    return DownloadRecord(
      projectId: projectId,
      path: path,
      fileName: json['fileName'] as String? ?? 'index.zip',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      downloadedAt: downloadedAt,
    );
  }

  factory DownloadRecord.fromJson(Map<String, dynamic> json) {
    return tryParse(json) ??
        (throw FormatException('Bad download record'));
  }
}

/// Reads and writes [DownloadRecord]s in `shared_preferences`.
///
/// Keyed by `uid + projectId` so two accounts on one device never see each
/// other's downloads. Every method is best-effort: a storage failure must never
/// break the download itself, so reads return null and writes are swallowed
/// (with a debug log).
class DownloadStore {
  DownloadStore();

  static const String _prefix = 'download.v1';

  String _key(String uid, String projectId) => '$_prefix.$uid.$projectId';

  Future<DownloadRecord?> read({
    required String uid,
    required String projectId,
  }) async {
    if (uid.isEmpty || projectId.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(uid, projectId));
      if (raw == null) return null;
      return DownloadRecord.tryParse(jsonDecode(raw));
    } on Object catch (error) {
      debugPrint('DownloadStore.read failed: $error');
      return null;
    }
  }

  Future<void> write({
    required String uid,
    required DownloadRecord record,
  }) async {
    if (uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(uid, record.projectId),
        jsonEncode(record.toJson()),
      );
    } on Object catch (error) {
      debugPrint('DownloadStore.write failed: $error');
    }
  }

  Future<void> remove({required String uid, required String projectId}) async {
    if (uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(uid, projectId));
    } on Object catch (error) {
      debugPrint('DownloadStore.remove failed: $error');
    }
  }
}
