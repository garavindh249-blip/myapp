import 'package:cloud_firestore/cloud_firestore.dart';

/// A server-written purchase record, `purchases/{studentUid}__{projectId}`.
///
/// READ-ONLY ON THE CLIENT. The document is written exclusively by the
/// service account (see `firestore.rules`, which grants no client
/// create/update/delete on `purchases`), so a `status` of `verified` read here
/// is server truth about a captured and fulfilled payment — NEVER a value the
/// app itself supplied.
///
/// That distinction is why the My Purchases list can render "Paid" straight
/// from this field while the actual download stays gated behind the
/// `project-download` function, which re-checks the same stored status. The
/// list is a rendering of server truth; it is not an entitlement of its own.
class Purchase {
  /// Document id, `{studentUid}__{projectId}`.
  final String id;

  final String studentUid;
  final String projectId;
  final String sellerUid;
  final String chatId;

  /// `pending` | `verified` | `failed` | `cancelled` (see the backend).
  final String status;

  /// Price actually recorded for this purchase, in paise.
  final int amountPaise;
  final String currency;

  /// Title stored on the purchase at fulfilment time.
  ///
  /// Kept even if the project document is later deleted, so the list still
  /// shows the student what they bought.
  final String projectTitle;

  /// True when the backend resolved an archive for this purchase. The download
  /// function reads the archive from the STORED purchase, not from the project
  /// document, so a purchase with an archive stays downloadable even after the
  /// project is delisted.
  final bool hasArchive;

  final String? razorpayPaymentId;
  final String? failureReason;

  final DateTime? verifiedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Purchase({
    required this.id,
    required this.studentUid,
    required this.projectId,
    required this.sellerUid,
    required this.chatId,
    required this.status,
    required this.amountPaise,
    required this.currency,
    required this.projectTitle,
    this.hasArchive = false,
    this.razorpayPaymentId,
    this.failureReason,
    this.verifiedAt,
    this.createdAt,
    this.updatedAt,
  });

  static const String statusPending = 'pending';
  static const String statusVerified = 'verified';
  static const String statusFailed = 'failed';
  static const String statusCancelled = 'cancelled';

  /// True only for a completed, fulfilled payment. This is the ONLY status the
  /// My Purchases list treats as a purchase.
  bool get isVerified => status == statusVerified;

  /// Whole rupees for display. Prices are stored in paise.
  int get amountRupees => amountPaise ~/ 100;

  /// The timestamp to order and display by.
  ///
  /// `verifiedAt` is preferred because that is the moment the purchase became
  /// real; the others are fallbacks so a partially written record still has a
  /// stable position instead of sorting as "unknown".
  DateTime get purchasedAt =>
      verifiedAt ??
      createdAt ??
      updatedAt ??
      DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime? _date(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  static int _int(Object? value) => value is num ? value.toInt() : 0;

  static String _string(Object? value) => value is String ? value : '';

  /// A tolerant parser.
  ///
  /// A hand-edited or partially written document must degrade rather than
  /// throw, so one odd record cannot blank the whole screen.
  factory Purchase.fromMap(Map<String, dynamic> data, {String id = ''}) {
    final archiveFileId = data['archiveFileId'];
    return Purchase(
      id: id,
      studentUid: _string(data['studentUid']),
      projectId: _string(data['projectId']),
      sellerUid: _string(data['sellerUid']),
      chatId: _string(data['chatId']),
      status: _string(data['status']),
      amountPaise: _int(data['amountPaise']),
      currency: data['currency'] is String
          ? data['currency'] as String
          : 'INR',
      projectTitle: _string(data['projectTitle']),
      hasArchive: archiveFileId is String && archiveFileId.isNotEmpty,
      razorpayPaymentId: data['razorpayPaymentId'] as String?,
      failureReason: data['failureReason'] as String?,
      verifiedAt: _date(data['verifiedAt']),
      createdAt: _date(data['createdAt']),
      updatedAt: _date(data['updatedAt']),
    );
  }

  factory Purchase.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) => Purchase.fromMap(doc.data() ?? const <String, dynamic>{}, id: doc.id);
}
