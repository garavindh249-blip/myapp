/**
 * FCM background service worker for the web build.
 *
 * Firebase's own compat SDK is imported from a PINNED version (never the bare
 * "latest" alias) so a future release can never silently change the delivery
 * behaviour of a deployed build. Bump the version deliberately.
 *
 * Tap routing is handled HERE rather than with `webpush.fcmOptions.link`:
 * a link is resolved against the origin and needs a real https host, so it
 * does nothing on `localhost` (where `flutter run -d chrome` serves) and it
 * cannot pick a Flutter client-side route. Instead the click is turned into a
 * postMessage to the already-open app tab, with a query-parameter fallback for
 * the case where no tab is open.
 *
 * The payload contract is deliberately tiny and mirrors the notify-push Edge
 * Function: { type, chatId?, requestId? }. No message text, no request title
 * and no description ever travels in the payload.
 */

importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');

// The Web Push VAPID public key. This is PUBLIC by design — it identifies the
// push service and grants no authority on its own. The matching private key
// never leaves the Firebase console and is never used by this file.
const VAPID_PUBLIC_KEY = 'BNsUB4d2zRdt3XWQfvJ3MbNz2gbTBYyJchfzE5XLdI-02wn6OjAv80hiMXQAFNrqfdkQjGcVfiytZpCRMxEOZI8';

firebase.initializeApp({
  apiKey: 'AIzaSyBBLncvhs1mmZbtJDagERBXgWL9VlgIw9U',
  authDomain: 'student-project-app-4827.firebaseapp.com',
  projectId: 'student-project-app-4827',
  messagingSenderId: '761172109014',
  appId: '1:761172109014:web:ef531884e9bd9395fe8b77',
});

const messaging = firebase.messaging();

/** Keeps { type, chatId, requestId } and drops anything unexpected. */
function readRoute(data) {
  const type = data && typeof data.type === 'string' ? data.type : '';
  const route = {};
  if (type === 'chat_message') route.type = 'chat_message';
  else if (type === 'new_request') route.type = 'new_request';
  else if (type === 'request_update') route.type = 'request_update';
  else return null;

  if (typeof data.chatId === 'string' && data.chatId) route.chatId = data.chatId;
  if (typeof data.requestId === 'string' && data.requestId) {
    route.requestId = data.requestId;
  }
  return route;
}

/**
 * Serialises a route into the `?notif=` query parameter the Flutter web build
 * reads at startup. Only ids travel, never content.
 */
function notifQuery(route) {
  const parts = ['type=' + encodeURIComponent(route.type)];
  if (route.chatId) parts.push('chatId=' + encodeURIComponent(route.chatId));
  if (route.requestId) parts.push('requestId=' + encodeURIComponent(route.requestId));
  return parts.join('&');
}

messaging.onBackgroundMessage((payload) => {
  // Shown by the browser itself when the tab is hidden or closed, so this only
  // needs to build the options.
  const notification = (payload.notification || {});
  const title = notification.title || 'Student Project App';
  const options = {
    body: notification.body || '',
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    tag: (payload.data && payload.data.dedupeKey) || undefined,
    // Only the NEWEST notification for the same thing should stack up.
    renotify: false,
    data: payload.data || {},
  };
  return self.registration.showNotification(title, options);
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();

  const route = readRoute(event.notification.data);
  if (!route) {
    event.waitUntil(clients.openWindow('./'));
    return;
  }

  event.waitUntil(
    (async () => {
      // Prefer waking the tab that is already open: no reload, no lost state.
      const all = await clients.matchAll({
        type: 'window',
        includeUncontrolled: true,
      });
      const app = all.find((c) => {
        try {
          const url = new URL(c.url);
          return url.origin === self.location.origin;
        } catch (e) {
          return false;
        }
      });

      if (app) {
        app.postMessage({ type: 'notification_click', route: route });
        if ('focus' in app) return app.focus();
        return undefined;
      }

      // Nothing open: start the app with the route in the query string, which
      // the Dart side reads once at startup and then strips.
      return clients.openWindow('./?notif=' + notifQuery(route));
    })(),
  );
});

// Handles the case where the app was closed and the OS/browser relaunched it.
self.addEventListener('push', function (event) {
  if (!event.data) return;
  try {
    const payload = event.data.json();
    if (payload && payload.notification && payload.notification.title) {
      event.waitUntil(
        self.registration.showNotification(payload.notification.title, {
          body: payload.notification.body || '',
          icon: '/icons/Icon-192.png',
          data: payload.data || {},
        }),
      );
    }
  } catch (e) {
    event.waitUntil(
      self.registration.showNotification('Student Project App', {
        body: 'You have a new update.',
        icon: '/icons/Icon-192.png',
      }),
    );
  }
});