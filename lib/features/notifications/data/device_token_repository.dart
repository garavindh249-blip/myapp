/// Web Push (VAPID) public key.
///
/// PUBLIC by design: it identifies the push service to the browser and grants
/// no authority on its own. The matching private key never leaves the Firebase
/// project settings and is never used by this app.
///
/// Chrome refuses to mint a registration token without it, and the browser SDK
/// cannot read it out of the service worker, so it has to be passed here.
String kWebPushVapidKey =
    'BNsUB4d2zRdt3XWQfvJ3MbNz2gbTBYyJchfzE5XLdI-02wn6OjAv80hiMXQAFNrqfdkQjGcVfiytZpCRMxEOZI8';

/// Where web/firebase-messaging-sw.js is served from.
String kWebServiceWorkerPath = '/firebase-messaging-sw.js';

// ---------------------------------------------------------------------------
// CHANGED (Step 10)
// ---------------------------------------------------------------------------
// This file used to hold `DeviceTokenRepository`, `DeviceRegistration` and
// `unregisterDevice`, which wrote and deleted FCM tokens as documents under
// Firestore `users/{uid}/devices`. All of that is gone:
//
//   * the app no longer writes anything under `users/{uid}/devices`;
//   * tokens now live in the Supabase `fcm_tokens` table, written only by the
//     `register-token` Edge Function;
//   * `send-push` reads that table, so nothing depends on the Firestore device
//     documents any more.
//
// Keeping the Firestore repository would have been actively harmful: two
// sources of truth for "which devices does this user have" is how a push ends
// up going to a stale token while a live one is never contacted.
//
// Only the two web constants above remain, because the browser needs them to
// issue a token at all.
// ---------------------------------------------------------------------------
