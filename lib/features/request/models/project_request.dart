import 'package:cloud_firestore/cloud_firestore.dart';

class ProjectRequest {
  final String id;
  final String uid;
  final String studentName;
  final String college;
  final String department;
  final String email;
  final String title;
  final String description;
  final Timestamp finalSubmissionDate;
  final String status;
  final String? chatId;
  final Timestamp createdAt;
  final Timestamp updatedAt;

  /// Price the owner quoted, in whole rupees.
  ///
  /// `null` means either "no quote yet" or "quote cleared" — both look the
  /// same to the student. IMPORTANT: an explicit null is meaningful (Firestore
  /// stores it), so owner writes must NOT go through [toFirestore], which
  /// strips nulls and would delete the key instead of clearing it.
  final int? quotedPrice;

  /// Whether the owner has opened this request.
  ///
  /// ABSENT on every request created before this feature. A missing field is
  /// treated as NOT seen, so older requests show the unread dot once.
  final bool seenByOwner;

  /// When the owner last changed the status.
  final Timestamp? statusUpdatedAt;

  ProjectRequest({
    required this.id,
    required this.uid,
    required this.studentName,
    required this.college,
    required this.department,
    required this.email,
    required this.title,
    required this.description,
    required this.finalSubmissionDate,
    required this.status,
    this.chatId,
    required this.createdAt,
    required this.updatedAt,
    this.quotedPrice,
    this.seenByOwner = false,
    this.statusUpdatedAt,
  });

  /// True while the owner has never opened this request.
  bool get isUnseen => !seenByOwner;

  bool get hasQuotedPrice => quotedPrice != null;

  factory ProjectRequest.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data()!;
    return ProjectRequest(
      id: doc.id,
      uid: data['uid'] as String,
      studentName: data['studentName'] as String,
      college: data['college'] as String,
      department: data['department'] as String,
      email: data['email'] as String? ?? '',
      title: data['title'] as String,
      description: data['description'] as String,
      finalSubmissionDate: data['finalSubmissionDate'] as Timestamp,
      status: data['status'] as String,
      chatId: data['chatId'] as String?,
      createdAt: data['createdAt'] as Timestamp,
      updatedAt: data['updatedAt'] as Timestamp,
      // Safe defaults: these three fields do not exist on older requests.
      quotedPrice: (data['quotedPrice'] as num?)?.toInt(),
      seenByOwner: data['seenByOwner'] as bool? ?? false,
      statusUpdatedAt: data['statusUpdatedAt'] as Timestamp?,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'uid': uid,
      'studentName': studentName,
      'college': college,
      'department': department,
      'email': email,
      'title': title,
      'description': description,
      'finalSubmissionDate': finalSubmissionDate,
      'status': status,
      'chatId': chatId,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      // Students never set the owner-only fields, but a new request must start
      // unseen so the owner gets the dot and the badge.
      'seenByOwner': seenByOwner,
      // quotedPrice / statusUpdatedAt are deliberately NOT written here: this
      // map is what a student creates, and those are the owner's to set.
    }..removeWhere((_, v) => v == null);
  }
}
