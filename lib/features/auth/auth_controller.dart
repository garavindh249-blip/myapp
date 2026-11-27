import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

 
import '../notifications/services/token_registration_service.dart';

class AppUser {
  final String uid;
  final String? email;
  final String? photoUrl;
  final String? displayName;

  AppUser({
    required this.uid,
    this.email,
    this.photoUrl,
    this.displayName,
  });
}

class UserProfile {
  final String name;
  final String college;
  final String department;
  final String? photoUrl;
  final String? email;
  final bool isTest;
  final DateTime? createdAt;

  UserProfile({
    required this.name,
    required this.college,
    required this.department,
    this.photoUrl,
    this.email,
    this.isTest = false,
    this.createdAt,
  });

  factory UserProfile.fromFirestore(Map<String, dynamic> data) {
    return UserProfile(
      name: data['name'] as String? ?? '',
      college: data['college'] as String? ?? '',
      department: data['department'] as String? ?? '',
      photoUrl: data['photoUrl'] as String?,
      email: data['email'] as String?,
      isTest: data['isTest'] as bool? ?? false,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Whether the "Skip login" developer button may appear at all.
///
/// RE-ADDED (Step 9) after it was removed, for LOCAL TESTING ONLY.
///
/// Two independent conditions must both hold, and that is deliberate:
///
///  * `kDebugMode` — a compile-time constant. In a release build it is `false`,
///    so this whole expression is `false` and the button is never constructed.
///    This is the guarantee that matters.
///  * `ENABLE_SKIP_LOGIN` — a `--dart-define`. Being off by default means a
///    normal `flutter run` does NOT show the button either; you have to ask for
///    it explicitly.
///
/// So an accidental `flutter build appbundle` cannot ship it, and even someone
/// who copies the flag into a release build gets nothing, because `kDebugMode`
/// is still false.
///
///   flutter run -d chrome --dart-define=ENABLE_SKIP_LOGIN=true
///
/// Requires the Firebase **Anonymous** sign-in provider to still be ENABLED.
/// Do not disable that provider in the console until the test-data cleanup is
/// finished (see docs/release-checklist.md section 3).
const bool kSkipLoginEnabled =
    kDebugMode && bool.fromEnvironment('ENABLE_SKIP_LOGIN');

/// Credentials for the debug-only "Test Login" button, supplied at BUILD time:
///
///   flutter run -d chrome \
///     --dart-define=TEST_LOGIN_EMAIL=testing123@gmail.com \
///     --dart-define=TEST_LOGIN_PASSWORD=...
///
/// SECURITY: a `--dart-define` value is inlined into the client bundle. On the
/// web it is NOT secret storage — anyone who downloads the build can read it.
/// That is tolerated only because this is a local helper for a throwaway test
/// account. Never point it at a real user's account.
const String kTestLoginEmail = String.fromEnvironment('TEST_LOGIN_EMAIL');
const String kTestLoginPassword =
    String.fromEnvironment('TEST_LOGIN_PASSWORD');

/// Whether the "Test Login" button may be built at all.
///
/// `kDebugMode` is a compile-time constant and is `false` in every release
/// build, so the button cannot exist there even if the defines are passed. The
/// two non-empty checks keep a plain `flutter run` (no defines) free of a dead
/// button, since there would be no credentials to sign in with.
const bool kTestLoginEnabled = kDebugMode &&
    kTestLoginEmail != '' &&
    kTestLoginPassword != '';


class AuthException implements Exception {
  final String message;
  AuthException(this.message);

  @override
  String toString() => message;
}

final authStateProvider = StreamProvider<AppUser?>((ref) {
  return FirebaseAuth.instance.authStateChanges().map((user) {
    if (user == null) return null;
    return AppUser(
      uid: user.uid,
      email: user.email,
      photoUrl: user.photoURL,
      displayName: user.displayName,
    );
  });
});

final userProfileProvider = StreamProvider<UserProfile?>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .snapshots()
      .map(
        (snap) => snap.exists ? UserProfile.fromFirestore(snap.data()!) : null,
      );
});

class AuthController {
  final Ref ref;
  AuthController(this.ref);

  Future<void> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
        return;
      }
      await GoogleSignIn.instance.initialize();
      final googleUser = await GoogleSignIn.instance.authenticate();
      final googleAuth = googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: null,
        idToken: googleAuth.idToken,
      );
      await FirebaseAuth.instance.signInWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' || e.code == 'canceled') return;
      throw AuthException(_friendlyAuthMessage(e));
    } on AuthException {
      rethrow;
    } catch (_) {
      throw AuthException(
        'Could not sign in with Google. Please try again.',
      );
    }
  }

  /// DEVELOPMENT ONLY — creates an anonymous test account.
  ///
  /// Reachable only when [kSkipLoginEnabled] is true, which is only ever true in
  /// a debug build launched with the explicit flag. This creates a REAL anonymous
  /// Firebase account and a REAL `users/{uid}` document marked `isTest: true`, so
  /// every account made this way is test data that must be removed before
  /// launch. The uid suffix makes two profiles distinguishable in the owner inbox,
  /// which matters when testing chat across two browser windows.
  Future<void> signInWithTestAccount() async {
    final cred = await FirebaseAuth.instance.signInAnonymously();
    final uid = cred.user?.uid;
    if (uid == null) {
      throw AuthException('Could not create a test account.');
    }

    final suffix = uid.length <= 4 ? uid : uid.substring(uid.length - 4);

    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'name': 'Test Student $suffix',
      'college': 'Test College',
      'department': 'CSE',
      'email': null,
      'photoUrl': null,
      'isTest': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// DEVELOPMENT ONLY — signs in to the real Firebase account whose email and
  /// password were passed as `--dart-define`s. Reachable only when
  /// [kTestLoginEnabled] is true, i.e. a debug build with both defines set.
  ///
  /// This is a genuine `signInWithEmailAndPassword` against the same
  /// [FirebaseAuth] instance the rest of the app uses: no fake session, no
  /// bypass. Navigation is deliberately NOT done here — [authStateProvider]
  /// emits and the router's redirect takes over, exactly as it does for
  /// [signInWithGoogle].
  ///
  /// Credentials are never logged, in success or failure.
  Future<void> signInWithTestEmailAndPassword() async {
    // Defence in depth: no button exists in release, but a stray call must not
    // reach Firebase with empty credentials either.
    if (!kTestLoginEnabled) {
      throw AuthException('Test login is not enabled in this build.');
    }

    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: kTestLoginEmail,
        password: kTestLoginPassword,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthException(_friendlyTestLoginMessage(e));
    } on AuthException {
      rethrow;
    } catch (_) {
      throw AuthException(
        'Could not sign in to the test account. Please try again.',
      );
    }
  }

  /// Signs out, removing this device's push token FIRST.
  ///
  /// CHANGED (Step 10): the token is now removed from the `fcm_tokens` table
  /// through `register-token` with action "unregister", instead of deleting a
  /// Firestore document under `users/{uid}/devices`. Writing to that
  /// collection has stopped entirely.
  ///
  /// The ORDER is still load-bearing: the server derives the uid from the
  /// Firebase ID token, so once `signOut()` has run there is no credential left
  /// to prove whose row to delete. The row would be orphaned and the owner would
  /// keep pushing to a device that no longer belongs to this account.
  ///
  /// Best effort: a failed unregister must never block signing out.
  /// The `users/{uid}` profile document is left in place on purpose.
  Future<void> signOut() async {
    // Best-effort push token unregistration in background without blocking sign out
    unawaited(
      PushRegistrationService().unregisterCurrentToken().catchError((_) {}),
    );

    try {
      if (!kIsWeb) {
        await GoogleSignIn.instance.signOut();
      }
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      throw AuthException('Could not sign out. Please try again.');
    }
  }

  Future<void> saveProfile({
    required String name,
    required String college,
    required String department,
  }) async {
    await _writeProfile(name: name, college: college, department: department);
  }

  /// Edit Profile: updates `users/{uid}` AND, when the student already has a
  /// chat document, the SAME display fields on `chats/{uid}` — in ONE batch.
  ///
  /// The chat document is what the owner inbox row and the chat banner read,
  /// so without this the owner would keep seeing the old name and college.
  /// When the chat does not exist yet (the student has never messaged), only
  /// the user document is written; the chat is created later with the current
  /// profile values.
  Future<void> updateProfile({
    required String name,
    required String college,
    required String department,
  }) async {
    await _writeProfile(name: name, college: college, department: department);
  }

  Future<void> _writeProfile({
    required String name,
    required String college,
    required String department,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw AuthException('You are not signed in.');

    final firestore = FirebaseFirestore.instance;
    final clean = {
      'name': name.trim(),
      'college': college.trim(),
      'department': department.trim(),
    };

    // Read first: a student only has a chat document once they have sent a
    // message, and the two writes below must land together or not at all.
    final chatRef = firestore.collection('chats').doc(user.uid);
    final chat = await chatRef.get();
    final hasChat = chat.exists;

    final batch = firestore.batch();

    batch.set(firestore.collection('users').doc(user.uid), <String, Object?>{
      ...clean,
      'email': user.email,
      'photoUrl': user.photoURL,
      'isTest': false,
      'createdAt': FieldValue.serverTimestamp(),
    });

    if (hasChat) {
      // Same display fields the owner inbox row and the chat banner read.
      batch.update(chatRef, <String, Object?>{
        'studentName': clean['name'],
        'college': clean['college'],
        'department': clean['department'],
        'photoUrl': user.photoURL,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
  }

  /// Failure copy for [signInWithTestEmailAndPassword].
  ///
  /// Names the define that is wrong, because the person seeing this message is
  /// the developer who launched the build. The auth code is safe to show: it
  /// carries no part of the password.
  static String _friendlyTestLoginMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'The configured TEST_LOGIN_EMAIL is not a valid email address.';
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-credential':
        return 'The test account email or password is incorrect. Check '
            'TEST_LOGIN_EMAIL and TEST_LOGIN_PASSWORD.';
      case 'user-disabled':
        return 'This test account has been disabled.';
      case 'operation-not-allowed':
        return 'Email/password sign-in is not enabled for this Firebase project.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      default:
        return 'Could not sign in to the test account (${e.code}).';
    }
  }

  static String _friendlyAuthMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'account-exists-with-different-credential':
        return 'An account already exists with this email. Try signing in another way.';
      case 'invalid-credential':
        return 'Your sign-in session has expired. Please try again.';
      case 'user-disabled':
        return 'This account has been disabled.';
      default:
        return 'Could not sign in with Google. Please try again.';
    }
  }
}

final authControllerProvider = Provider<AuthController>(
  (ref) => AuthController(ref),
);
