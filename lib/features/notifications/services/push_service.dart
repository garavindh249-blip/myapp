import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../profile/constants/app_info.dart';

// Resolves to a web-only implementation on the web and a no-op everywhere
// else. Never import `package:web` from here directly: it breaks the Android
// build and the analyzer will not tell you.
import 'web_tap_storage.dart';

/// The three things a notification tap can ask the app to open.
sealed class NotificationRoute {
  NotificationRoute();
}

/// A chat: `chatId` is always the student's uid.
class ChatRoute extends NotificationRoute {
  ChatRoute(this.chatId);
  final String chatId;
}

/// The owner's Requests tab.
class RequestsTabRoute extends NotificationRoute {
  RequestsTabRoute();
}

/// The student's My Requests list.
class MyRequestsRoute extends NotificationRoute {
  MyRequestsRoute();
}

/// The in-app Notification Center itself.
class NotificationsRoute extends NotificationRoute {
  NotificationsRoute();
}

/// Parses the data payload of a message into a route.
///
/// The payload contract is `{ type, chatId?, requestId? }` and nothing else —
/// the Edge Function never puts message text, a request title or a price in
/// it. An unrecognised payload returns null and the app opens normally rather
/// than guessing.
NotificationRoute? routeFromData(Map<String, dynamic> data) {
  final type = data['type'];
  if (type is! String) return null;

  switch (type) {
    case 'chat_message':
      final chatId = data['chatId'];
      if (chatId is String && chatId.isNotEmpty) return ChatRoute(chatId);
      return null;

    // `new_request` only ever goes to the OWNER, so this is the owner's
    // Requests tab.
    case 'new_request':
      return RequestsTabRoute();

    // CHANGED (Step 10): `request_status` and `price_quote` are the two types
    // the new send-push function produces. `request_update` is kept because
    // the in-app Notification Center still writes rows with that shape, and an
    // older delivered notification must keep routing correctly.
    case 'request_status':
    case 'price_quote':
    case 'request_update':
      return MyRequestsRoute();

    default:
      // 'test' and anything unrecognised open the app normally rather than
      // guessing at a destination.
      return null;
  }
}

/// Android channel every notification is posted to.
///
/// The id MUST match `com.google.firebase.messaging.default_notification_channel_id`
/// in AndroidManifest.xml, so a notification shown by the system and one shown
/// by this app land in the same place.
String kNotificationChannelId = 'student_project_notifications';
String kNotificationChannelName = 'Updates';

/// One-shot latch, so a route is never navigated to twice in one app session.
bool _webTapConsumed = false;

/// Takes a notification tap that the WEB service worker handed over.
///
/// Two handovers exist and both are needed:
///
///  * **No tab was open.** The worker cannot use `postMessage` to a window it
///    has not opened, so it launches `./?notif=type=...&chatId=...`. That
///    query parameter is read here.
///  * **A tab was already open.** The worker postMessages the route to that
///    tab, which the compiled Flutter app has no listener for, so
///    `web/index.html` stores it in localStorage instead. Flutter web reports
///    the tab becoming visible again as [AppLifecycleState.resumed], which is
///    when such a tap actually happens, so the caller drains this on resume.
///
/// Without both, tapping a web notification either did nothing or simply
/// reopened the app on whatever screen it was left on.
///
/// Always returns null off the web, so callers need no platform branch.
Future<NotificationRoute?> takePendingWebTap() async {
  if (!kIsWeb || _webTapConsumed) return null;

  // (a) the query parameter
  final params = Uri.base.queryParameters;
  final type = params['type'];
  if (type != null && type.isNotEmpty) {
    final route = routeFromData(<String, dynamic>{
      'type': type,
      'chatId': params['chatId'],
      'requestId': params['requestId'],
    });
    if (route != null) {
      _webTapConsumed = true;
      return route;
    }
  }

  // (b) the localStorage hand-off
  final raw = await takePendingWebTapRaw();
  if (raw == null) return null;

  final route = routeFromData(raw);
  if (route == null) return null;
  _webTapConsumed = true;
  return route;
}

/// Wires Firebase Cloud Messaging to this app.
///
/// Three responsibilities, and nothing else:
///   * ask for permission, but only when the user asks for it
///   * show a notification when a message arrives while the app is open
///   * turn a tap into a [NotificationRoute]
class PushService {
  PushService({
    FirebaseMessaging? messaging,
    FlutterLocalNotificationsPlugin? local,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _local = local ?? FlutterLocalNotificationsPlugin();

  final FirebaseMessaging _messaging;
  final FlutterLocalNotificationsPlugin _local;

  bool _started = false;

  /// Android channel every notification is posted to.
  ///
  /// The id MUST match `com.google.firebase.messaging.default_notification_channel_id`
  /// in AndroidManifest.xml, so a notification shown by the system and one shown
  /// by this app land in the same place.
  ///
  /// CHANGED (Step 10): importance is now [Importance.max].
  ///
  /// `max` is the only level that produces a heads-up banner while the app is
  /// closed, which is the whole point of this task. `high` renders a silently
  /// in the shade on many OEM skins, which reads to the user as "nothing
  /// arrived".
  ///
  /// Android applies channel importance ONCE, at creation: changing it later
  /// has no effect on an app that already installed the old channel. A user on
  /// an old build must uninstall and reinstall to pick up the new level.
  Future<void> ensureChannel() async {
    if (kIsWeb) return;
    try {
      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              kNotificationChannelId,
              kNotificationChannelName,
              description: 'Messages, requests and status updates',
              importance: Importance.max,
            ),
          );
    } catch (_) {
      // A missing channel must never stop the rest of setup.
    }
  }

  /// Starts the background and foreground handlers.
  ///
  /// Safe to call more than once.
  Future<void> start({
    required void Function(NotificationRoute route) onRoute,
    void Function(RemoteMessage message)? onForeground,
  }) async {
    if (_started) return;
    _started = true;

    // The web build renders foreground notifications with its OWN service
    // worker, and Chrome shows nothing when the tab is already focused, so the
    // local plugin is only wired up on the native side.
    if (!kIsWeb) {
      await ensureChannel();
      try {
        await _local.initialize(
          settings: InitializationSettings(
            // CHANGE (Step 9): was '@mipmap/ic_launcher'. A status-bar icon must be a
            // white-on-transparent SILHOUETTE, not the full-colour launcher
            // square. It also has to match
            // com.google.firebase.messaging.default_notification_icon in
            // AndroidManifest.xml, so a notification drawn by the system and
            // one drawn by this app look identical.
            android: AndroidInitializationSettings(
              '@drawable/ic_stat_notification',
            ),
          ),
        );
      } catch (_) {
        // Local notifications are an enhancement; never a hard dependency.
      }
    }

    // `onMessage` / `onMessageOpenedApp` are static on FirebaseMessaging; they
    // are single-subscription streams, so they must be listened to once, here.
    FirebaseMessaging.onMessage.listen((message) async {
      onForeground?.call(message);
      if (!kIsWeb) await _showForeground(message);
    });

    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final route = routeFromData(message.data);
      if (route != null) onRoute(route);
    });

    // A tap that launched the app from cold start.
    final initial = await _messaging.getInitialMessage();
    if (initial != null) {
      final route = routeFromData(initial.data);
      if (route != null) onRoute(route);
    }
  }

  /// Current permission state for this device.
  Future<NotificationSettings> settings() =>
      _messaging.getNotificationSettings();

  /// Asks the OS or browser for permission.
  ///
  /// MUST be called from a user gesture: every platform either requires one or
  /// silently auto-denies a request made without one. Returns the state
  /// afterwards so the caller can explain a refusal.
  ///
  /// On Android this single call covers the `POST_NOTIFICATIONS` runtime
  /// permission as well: firebase_messaging's Android implementation requests
  /// it itself and maps the result onto `authorizationStatus`.
  Future<NotificationSettings> requestPermission() async {
    return _messaging.requestPermission();
  }

  /// Shows a notification for a message that arrived while the app was open.
  ///
  /// Web is deliberately skipped: a focused tab shows nothing in Chrome, and
  /// the app's live Firestore listeners already update the screen.
  Future<void> _showForeground(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    try {
      await _local.show(
        id: message.hashCode & 0x7FFFFFFF,
        title: notification.title ?? AppInfo.appName,
        body: notification.body ?? '',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            kNotificationChannelId,
            kNotificationChannelName,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    } catch (_) {
      // A failed local notification must never surface to the user.
    }
  }
}

/// Background isolate entry point.
///
/// Android requires the handler to be registered before the app finishes
/// starting, which is why this is a top-level function in its own file and is
/// called from `main()` rather than being created here.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // The notification itself is drawn by the system using the channel in the
  // manifest. Dart is not even reached on Android for a background message, so
  // there is nothing to do but acknowledge it.
}
