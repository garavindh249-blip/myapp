import 'package:firebase_messaging/firebase_messaging.dart';

/// Background isolate entry point for Firebase Cloud Messaging.
///
/// Must be a top-level function in its own library: Android requires the
/// background handler to be registered before `runApp`, and `@pragma` on a
/// member of another class would be tree-shaken away.
///
/// A background message on Android is drawn entirely by the system, using the
/// `notification` block of the payload and the channel named in
/// AndroidManifest.xml. Dart is not invoked for it, so there is nothing to do
/// here beyond being a valid, non-throwing callback. It still has to exist,
/// because `FirebaseMessaging.onBackgroundMessage` requires one and it is what
/// keeps web's background delivery working through the service worker.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Intentionally empty. See the note above.
}
