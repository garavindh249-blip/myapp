/**
 * notify-push — sends one FCM push, after PROVING the event really happened.
 *
 * The client never supplies a target, a title or a body. It supplies only what
 * it just wrote, and this function re-reads that write through the Firestore
 * REST API using the CALLER'S OWN Firebase ID token, so the project's security
 * rules decide what the caller is allowed to see and do. A student cannot name
 * somebody else's chat, because the read of that chat is made as them.
 *
 * The service account is used for exactly two things: reading the TARGET's
 * device documents (the caller is never the target) and resolving the owner
 * uid from OWNER_EMAILS through Identity Toolkit.
 */

import { corsHeaders, handleCors, isOriginAllowed } from '../_shared/cors.ts';
import { extractBearerToken, getOwnerEmails, getOwnerUids, isOwnerCaller, verifyFirebaseToken, type Caller } from '../_shared/firebase-auth.ts';
// CHANGED (Step 10): `sendPush` is no longer used here. Push delivery moved to
// the `send-push` function, which reads tokens from the `fcm_tokens` table
// instead of Firestore `users/{uid}/devices`.
import { FIREBASE_PROJECT_ID, lookupUidByEmail, readServiceAccount } from '../_shared/fcm.ts';
// The in-app Notification Center row is written through the shared service
// account commit helper, so it uses the SAME correctly-shaped `:commit` payload
// as purchase fulfilment. An earlier revision hand-rolled a PATCH body with
// `updateMask`/`updateTransforms` as body fields, which Firestore rejects (a
// counter transform requires a `:commit`, and the mask/transform are siblings
// of `update`), so every bell write failed and surfaced as `bellFailed`.
import { commit, increment } from '../_shared/firestore-admin.ts';

const FIRESTORE_BASE = `https://firestore.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/databases/(default)/documents`;

/** An event older than this is treated as a replay, not a live trigger. */
const FRESHNESS_WINDOW_MS = 2 * 60 * 1000;
const RATE_LIMIT_PER_MINUTE = 30;
/** Owner uid -> email cache, so accounts:lookup is not called per message. */
const OWNER_UID_TTL_MS = 10 * 60 * 1000;

// ---------------------------------------------------------------------------
// Response helpers. Nothing here can ever receive the service account: the
// bodies are built from literals and booleans only.
// ---------------------------------------------------------------------------

function json(origin: string | null, status: number, body: unknown): Response {
  const headers = corsHeaders(origin);
  headers.set('Content-Type', 'application/json');
  // This response is per-user and must never sit in a shared cache.
  headers.set('Cache-Control', 'no-store');
  return new Response(JSON.stringify(body), { status, headers });
}

const badRequest = (o: string | null, code: string, extra: Record<string, unknown> = {}) =>
  json(o, 400, { ok: false, code, ...extra });
const forbidden = (o: string | null, code: string, reason?: string) =>
  json(o, 403, { ok: false, code, reason: reason ?? code });
const notFound = (o: string | null, code: string, extra: Record<string, unknown> = {}) =>
  json(o, 404, { ok: false, code, ...extra });
const tooMany = (o: string | null) => json(o, 429, { ok: false, code: 'rateLimited', reason: 'rateLimited' });
const upstream = (o: string | null) =>
  json(o, 502, { ok: false, code: 'pushUnavailable', reason: 'serviceAccountUnavailable', detail: 'service account unavailable' });

/**
 * The short machine-readable reason for a failure.
 *
 * Added in Step 9 because `code` alone was not enough to tell the causes
 * apart: an owner who was never configured, an owner lookup that failed, and
 * an event that is simply too old all arrived as the same opaque 404. The
 * client prints this, so it must stay short, stable and free of uids, emails,
 * tokens and message text.
 */
function ownerFailureReason(): string {
  if (lastOwnerLookupError === 'owner_not_configured') return 'ownerNotConfigured';
  if (lastOwnerLookupError !== null) return 'ownerLookupFailed';
  return 'ownerNotResolved';
}

// ---------------------------------------------------------------------------
// Rate limiting and dedupe.
//
// KNOWN LIMITATION, deliberately documented rather than hidden: all three
// counters below live in the memory of a single warm isolate. Supabase can run
// several instances of one function, so:
//
//   * `rateLimited` and `testRateLimited` are approximate. "5 test pushes per
//     hour" can be slightly exceeded when requests land on different
//     instances, and can be slightly under-counted. They are a guard against a
//     runaway client, not a security control.
//   * `firstSight` can see the same event on two instances, which for a
//     GROUPED chat row means `count` may increment by 2 for one message.
//
// Making either exact needs shared state (a database or a KV store), which the
// free plan has no equivalent of for this purpose. The blast radius is one
// duplicated badge increment, and the client ignores a duplicate safely.
// ---------------------------------------------------------------------------

const rateHits = new Map<string, number[]>();

function rateLimited(uid: string): boolean {
  const now = Date.now();
  const recent = (rateHits.get(uid) ?? []).filter((t) => now - t < 60_000);
  if (recent.length >= RATE_LIMIT_PER_MINUTE) {
    rateHits.set(uid, recent);
    return true;
  }
  recent.push(now);
  rateHits.set(uid, recent);
  return false;
}

/** The test button gets its own, far smaller budget on a separate counter. */
const testHits = new Map<string, number[]>();
const TEST_LIMIT_PER_HOUR = 5;

function testRateLimited(uid: string): boolean {
  const now = Date.now();
  const recent = (testHits.get(uid) ?? []).filter((t) => now - t < 3_600_000);
  if (recent.length >= TEST_LIMIT_PER_HOUR) {
    testHits.set(uid, recent);
    return true;
  }
  recent.push(now);
  testHits.set(uid, recent);
  return false;
}

const seenEvents = new Map<string, number>();

/** Returns true the first time this exact event is seen, false on a repeat. */
function firstSight(eventKey: string): boolean {
  const now = Date.now();
  // Opportunistic cleanup keeps the map from growing without a timer.
  if (seenEvents.size > 2000) {
    for (const [key, at] of seenEvents) {
      if (now - at > FRESHNESS_WINDOW_MS * 4) seenEvents.delete(key);
    }
  }
  if (seenEvents.has(eventKey)) return false;
  seenEvents.set(eventKey, now);
  return true;
}

// ---------------------------------------------------------------------------
// Firestore REST with the caller's token (rules decide) and with the service
// account (rules bypassed).
// ---------------------------------------------------------------------------

interface FirestoreDoc {
  fields?: Record<string, unknown>;
}

function decodeValue(value: unknown): unknown {
  if (value === null || typeof value !== 'object') return null;
  const v = value as Record<string, unknown>;
  if (typeof v.stringValue === 'string') return v.stringValue;
  if (typeof v.booleanValue === 'boolean') return v.booleanValue;
  if (typeof v.integerValue === 'string') return Number(v.integerValue);
  if (typeof v.doubleValue === 'number') return v.doubleValue;
  if (typeof v.timestampValue === 'string') return new Date(v.timestampValue).getTime();
  if (v.mapValue !== undefined) return decodeFields(v.mapValue);
  // `arrayValue` is a loosely typed Firestore REST wrapper, so the nested
  // `values` property needs an explicit narrowing before it is read.
  const arrayValue = v.arrayValue as { values?: unknown } | undefined;
  if (Array.isArray(arrayValue?.values)) {
    return (arrayValue.values as unknown[]).map(decodeValue);
  }
  if (v.nullValue !== undefined) return null;
  return null;
}

function decodeFields(map: unknown): Record<string, unknown> {
  const raw = (map as { fields?: Record<string, unknown> } | undefined)?.fields ?? {};
  const out: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(raw)) out[key] = decodeValue(value);
  return out;
}

/**
 * Reads one document AS THE CALLER.
 *
 * Returns 'ok' with the decoded fields, 'denied' when the rules refused (a
 * 403 — the caller may not touch this path at all) or 'missing' (a 404). A
 * 403 and a 404 are deliberately reported differently: 'missing' means the
 * document is gone, which is a 404 for the user, while 'denied' must NOT
 * reveal whether it exists.
 */
async function readAsCaller(
  callerToken: string,
  path: string,
): Promise<{ status: 'ok'; fields: Record<string, unknown> } | { status: 'denied' | 'missing' }> {
  // The fetch itself is guarded: an unreachable Firestore is an ordinary
  // outcome here, not an exception. Letting it propagate used to surface as a
  // bare `verificationFailed` 400, which told the client nothing and hid the
  // fact that the message itself had been written perfectly well.
  let response: Response;
  try {
    response = await fetch(`${FIRESTORE_BASE}/${path}`, {
      headers: { Authorization: `Bearer ${callerToken}` },
    });
  } catch {
    return { status: 'missing' };
  }
  if (response.status === 404) return { status: 'missing' };
  if (response.status === 403) return { status: 'denied' };
  if (!response.ok) return { status: 'missing' };
  try {
    return { status: 'ok', fields: decodeFields(await response.json() as FirestoreDoc) };
  } catch {
    return { status: 'missing' };
  }
}

/** True when [value] is a Firestore timestamp inside the freshness window. */
function isFresh(value: unknown): boolean {
  if (typeof value !== 'number' || !Number.isFinite(value)) return false;
  const age = Date.now() - value;
  // A little clock tolerance, but never more than a few seconds into future.
  return age >= -5_000 && age <= FRESHNESS_WINDOW_MS;
}

// ---------------------------------------------------------------------------
// In-app Notification Center writes.
//
// Written with the SERVICE ACCOUNT, which bypasses rules — this is the only
// path that can create one, because the rules say `create: if false`. They are
// written for every verified event whether or not a push token exists, so the
// in-app bell works even with notifications switched off entirely.
// ---------------------------------------------------------------------------

/** Which row this event produces in the target's notification list. */
type NotificationType = 'message' | 'request' | 'status' | 'price' | 'payment';

interface InAppSpec {
  type: NotificationType;
  title: string;
  body: string;
  /** Stable document id. A stable id is what makes grouping possible. */
  docId: string;
  /** Grouped rows count messages instead of stacking one row per message. */
  grouped: boolean;
  data: Record<string, string>;
}

interface InAppResult {
  written: boolean;
  error: string | null;
}

async function writeInAppNotification(uid: string, spec: InAppSpec): Promise<InAppResult> {
  try {
    // ONE write through the shared `:commit` helper. `updateMask` and
    // `updateTransforms` are siblings of `update` at the `Write` level, and a
    // counter increment MUST go through `updateTransforms` — which only
    // `:commit` supports. The old hand-rolled PATCH nested them in the body,
    // so Firestore rejected every call and the bell never got a row.
    const fields: Record<string, unknown> = {
      type: spec.type,
      title: spec.title,
      body: spec.body,
      read: false,
      updatedAt: new Date(),
      data: spec.data,
    };

    // A grouped row counts messages instead of stacking one row per message;
    // the atomic increment transform makes two simultaneous messages both
    // count. Every other row is a single event, so its count is fixed at 1.
    fields.count = spec.grouped ? increment(1) : 1;

    await commit([
      {
        path: `users/${uid}/notifications/${spec.docId}`,
        fields,
        // Create-or-merge: the first event creates the row, later events update
        // it. No precondition, because both outcomes are valid here.
        mergeWithoutPrecondition: true,
      },
    ]);

    return { written: true, error: null };
  } catch (err) {
    const reason = err instanceof Error ? err.message : 'inapp_write_failed';
    return { written: false, error: reason.split('_').slice(0, 2).join('_') };
  }
}

// ---------------------------------------------------------------------------
// Owner uid resolution.
// ---------------------------------------------------------------------------

let ownerUidCache: { uids: string[]; at: number; source: OwnerSource } | null = null;
let lastOwnerLookupError: string | null = null;
let lastOwnerSource: OwnerSource = 'none';

/**
 * How the owner was resolved, for the machine-readable `reason` the client
 * prints. Never contains a uid, an email or any secret.
 */
type OwnerSource = 'uids' | 'emails' | 'none';

/**
 * The owner uid(s), resolved WITHOUT a network call whenever possible.
 *
 * Order is deliberate:
 *
 *   1. `OWNER_UIDS` — a Firebase UID needs no lookup at all. This is the fast
 *      path and the one that cannot fail on permissions.
 *   2. `OWNER_EMAILS` via Identity Toolkit `accounts:lookup` — the fallback,
 *      which needs the service account to hold that scope.
 *
 * The owner is NEVER read from the `users` collection: `users/{uid}.email` is
 * client-writable and could be forged to the owner's address.
 *
 * Every failure mode now records WHY, so the response can name it:
 *
 *   ownerNotConfigured  neither OWNER_UIDS nor OWNER_EMAILS is set
 *   ownerLookupFailed   emails were configured but the lookup failed/was empty
 */
async function ownerUids(): Promise<string[]> {
  const now = Date.now();
  if (ownerUidCache && now - ownerUidCache.at < OWNER_UID_TTL_MS) {
    lastOwnerSource = ownerUidCache.source;
    return ownerUidCache.uids;
  }

  // ---- 1. Direct UIDs. No lookup, no permission requirement. -----------
  const configuredUids = getOwnerUids();
  if (configuredUids.length > 0) {
    ownerUidCache = { uids: configuredUids, at: now, source: 'uids' };
    lastOwnerSource = 'uids';
    lastOwnerLookupError = null;
    return configuredUids;
  }

  // ---- 2. Fall back to the email lookup. ------------------------------
  const emails = getOwnerEmails();
  if (emails.length === 0) {
    ownerUidCache = { uids: [], at: now, source: 'none' };
    lastOwnerSource = 'none';
    lastOwnerLookupError = 'owner_not_configured';
    return [];
  }

  const uids: string[] = [];
  let failed = false;
  for (const email of emails) {
    let uid: string | null = null;
    // Minting the identitytoolkit scope can throw (a token-endpoint refusal,
    // for example). That is a CONFIGURATION fact about the function, not a
    // reason to fail the caller's request, so it is recorded and reported
    // instead of thrown — which is what turned an owner-lookup problem into an
    // unexplained `verificationFailed`.
    try {
      uid = await lookupUidByEmail(email, (reason) => {
        failed = true;
        lastOwnerLookupError = reason;
      });
    } catch (err) {
      failed = true;
      lastOwnerLookupError = safeReason(err);
    }
    // The uid is only ever used as a push target, never logged.
    if (uid) uids.push(uid);
  }

  // An email that resolved to nothing is a lookup failure, not a misconfiguration:
  // the secret is set, the answer was just empty.
  if (uids.length === 0 && !failed) {
    failed = true;
    lastOwnerLookupError = 'owner_lookup_returned_no_uid';
  }

  lastOwnerLookupError = failed ? lastOwnerLookupError ?? 'owner_not_found' : null;
  lastOwnerSource = uids.length > 0 ? 'emails' : 'none';
  ownerUidCache = { uids, at: now, source: lastOwnerSource };
  return uids;
}

// ---------------------------------------------------------------------------
// Notification text. Fixed templates only: no message body, no request title,
// no description ever leaves this function.
// ---------------------------------------------------------------------------

interface Notification {
  title: string;
  body: string;
  data: Record<string, string>;
}

/** The six statuses the Firestore rules accept. Anything else is not named. */
const STATUS_NAMES = new Set([
  'New', 'Discussing', 'Accepted', 'In progress', 'Delivered', 'Cancelled',
]);

interface Verified {
  targetUids: string[];
  notification: Notification;
  eventKey: string;
  /** The row this event writes into each target's notification list. */
  inApp: InAppSpec;
}

/**
 * A failed verification is a VALUE, not an exception: "you may not do this"
 * and "this no longer exists" are ordinary outcomes, and 'denied' must never
 * confirm to a caller that the document they were not allowed to read exists.
 */
type Verification = Verified | { error: 'denied' | 'missing' };

/**
 * Reduces a thrown error to something safe to return to a client.
 *
 * Only characters that occur in this codebase's own messages survive, and the
 * result is short. A stack trace, a document body or anything derived from the
 * credential can therefore never leave this function, while the operator can
 * still see WHICH step failed instead of a bare `verificationFailed`.
 */
function safeReason(err: unknown): string {
  const raw = err instanceof Error ? err.message : String(err ?? '');
  const cleaned = raw.replace(/[^A-Za-z0-9 _:/.-]/g, '').trim();
  return (cleaned || 'unknown').slice(0, 120);
}

Deno.serve(async (req) => {
  const origin = req.headers.get('origin');

  const preflight = handleCors(req);
  if (preflight) return preflight;

  // Server-side enforcement of the CORS allow-list; see telegram-file.
  if (!isOriginAllowed(origin)) {
    return forbidden(origin, 'originNotAllowed');
  }

  if (req.method !== 'POST') return badRequest(origin, 'methodNotAllowed', { reason: 'methodNotAllowed' });

  if (!readServiceAccount()) {
    // No credential detail is returned, only the fact that it is unusable.
    return upstream(origin);
  }

  // ---- caller identity -------------------------------------------------
  const idToken = extractBearerToken(req);
  if (!idToken) return json(origin, 401, { ok: false, code: 'missingToken', reason: 'missingToken' });

  let caller: Caller;
  try {
    caller = await verifyFirebaseToken(idToken);
  } catch {
    return json(origin, 401, { ok: false, code: 'invalidToken', reason: 'invalidToken' });
  }

  // ---- input -----------------------------------------------------------
  let body: { type?: unknown; chatId?: unknown; messageId?: unknown; requestId?: unknown };
  try {
    body = await req.json();
  } catch {
    return badRequest(origin, 'invalidJson', { reason: 'invalidJson' });
  }

  const type = typeof body.type === 'string' ? body.type : '';
  const chatId = typeof body.chatId === 'string' ? body.chatId : '';
  const messageId = typeof body.messageId === 'string' ? body.messageId : '';
  const requestId = typeof body.requestId === 'string' ? body.requestId : '';

  // ---- the diagnostic test button --------------------------------------
  //
  // CHANGED (Step 10): this branch no longer sends anything.
  //
  // Push delivery now belongs ENTIRELY to the `send-push` function, which
  // reads tokens from the `fcm_tokens` table. This function keeps one job:
  // proving an event really happened and writing the in-app Notification
  // Center row. Two delivery paths reading two different token stores is how a
  // single message ends up notifying twice, or not at all.
  //
  // The `test` type is likewise handled by send-push now. It is answered here
  // with a redirect so an older client that still calls notify-push for a test
  // is not left hanging on a silent 404.
  if (type === 'test') {
    if (testRateLimited(caller.uid)) return tooMany(origin);
    return json(origin, 200, {
      ok: false,
      code: 'movedToSendPush',
      reason: 'noTokens',
      detail: 'Push is delivered by the send-push function; the Notification '
        + 'Center is unaffected.',
      bellWritten: 0,
    });
  }

  if (rateLimited(caller.uid)) return tooMany(origin);

  let verified: Verification;
  try {
    verified = type === 'chat_message'
      ? await verifyChatMessage(caller, idToken, chatId, messageId)
      : type === 'new_request'
      ? await verifyNewRequest(caller, idToken, requestId)
      : type === 'request_update'
      ? await verifyRequestUpdate(caller, idToken, requestId)
      : { error: 'denied' };
  } catch (err) {
    // A verification failure is reported as an unusable request, never as the
    // underlying error, which could contain a credential or a document body.
    // `safeReason` narrows it to a short, character-filtered form so the
    // operator learns WHICH step failed without anything sensitive escaping.
    return badRequest(origin, 'verificationFailed', {
      reason: 'verificationFailed',
      detail: safeReason(err),
      event: type,
    });
  }

  if ('error' in verified) {
    // The reason is reported with the refusal. Previously both refusals came
    // back as a bare code, so "this is not your event" and "the owner could
    // not be resolved, so there was nobody to notify" were indistinguishable
    // from the client — which is the single most common reason a working
    // student→owner flow appeared dead.
    //
    // Step 9: the two are now separated by `reason`, and an owner that could
    // not be resolved gets its OWN reason rather than being reported as a
    // missing event — which is what produced the bare
    // "HTTP 404 code=eventNotFound" with no explanation.
    const ownerProblem = lastOwnerLookupError;
    if (verified.error === 'denied') {
      return forbidden(origin, 'notYourEvent', 'notYourEvent');
    }
    // A missing EVENT (the caller passed a chat/message id that is not theirs,
    // or that is older than the freshness window) is only the same outcome as
    // a broken owner lookup when the caller is not the owner. Distinguish the
    // two so the operator sees which one actually happened.
    const reason = ownerProblem !== null ? ownerFailureReason() : 'eventNotFound';
    return notFound(origin, 'eventNotFound', {
      reason,
      ownerLookupFailed: ownerProblem !== null,
      ownerSource: lastOwnerSource,
      detail: ownerProblem ?? 'event document not found or too old',
    });
  }

  if (!firstSight(verified.eventKey)) {
    return json(origin, 200, { ok: true, code: 'duplicate', reason: 'duplicate', sent: 0, failed: 0 });
  }

  // ---- in-app first, then push -----------------------------------------
  //
  // CHANGED (Step 10): this loop now writes ONLY the in-app Notification
  // Center row. All FCM sending and all Firestore `users/{uid}/devices` reads
  // were removed from this function; push belongs to `send-push` and tokens to
  // the `fcm_tokens` table. Keeping both paths would risk a double send.
  let inAppWritten = 0;
  let inAppError: string | null = null;

  for (const targetUid of verified.targetUids) {
    // Never notify the caller about their own action.
    if (targetUid === caller.uid) continue;

    const result = await writeInAppNotification(targetUid, verified.inApp);
    if (result.written) inAppWritten++;
    else inAppError = result.error;
  }

  // `reason` keeps the vocabulary the client already understands. `notDelivered`
  // is no longer meaningful here, because this function no longer delivers.
  const reason = inAppWritten > 0 ? 'sent' : 'bellFailed';

  console.log(`notify-push: reason=${reason} bellWritten=${inAppWritten}`);

  return json(origin, 200, {
    ok: inAppWritten > 0,
    code: inAppWritten > 0 ? 'bellWritten' : 'bellFailed',
    reason,
    // `sent` is kept at 0 rather than removed, so an older client that reads
    // these fields still parses the response.
    sent: 0,
    failed: 0,
    devices: 0,
    inAppWritten,
    inAppError,
    bellWritten: inAppWritten > 0,
    // Tells the caller where push actually happens now.
    pushHandledBy: 'send-push',
    ownerLookupFailed: lastOwnerLookupError !== null,
    ownerSource: lastOwnerSource,
    detail: lastOwnerLookupError,
  });
});

// ---------------------------------------------------------------------------
// Per-event verification.
// ---------------------------------------------------------------------------

/**
 * A message must have been written by the CALLER, and must be one the caller
 * was actually allowed to write. Both facts come from reading the message as
 * the caller: the rules permit a student to read only their own chat, so a
 * forged chatId comes back 403 rather than as somebody's data.
 */
async function verifyChatMessage(
  caller: Caller,
  idToken: string,
  chatId: string,
  messageId: string,
): Promise<Verification> {
  if (!chatId || !messageId) return { error: 'missing' };
  // Path segments must not contain a slash, or the read would target a
  // different document than the one the rules were asked about.
  if (chatId.includes('/') || messageId.includes('/')) return { error: 'denied' };

  const message = await readAsCaller(idToken, `chats/${chatId}/messages/${messageId}`);
  if (message.status !== 'ok') return { error: message.status };

  const fields = message.fields;
  if (fields.senderUid !== caller.uid) return { error: 'denied' };
  if (!isFresh(fields.createdAt)) return { error: 'denied' };

  const senderRole = typeof fields.senderRole === 'string' ? fields.senderRole : '';
  const messageType = typeof fields.type === 'string' ? fields.type : '';

  // The chat document supplies the display name. The caller can read it by
  // definition (they just wrote into it).
  const chat = await readAsCaller(idToken, `chats/${chatId}`);
  const studentName = chat.status === 'ok' && typeof chat.fields.studentName === 'string'
    ? chat.fields.studentName
    : '';

  const data: Record<string, string> = { type: 'chat_message', chatId };

  if (senderRole === 'student') {
    // Every message a student sends notifies the owner, which includes the
    // project card `openProjectChat` posts and every media type.
    const targets = await ownerUids();
    // Step 9: lastOwnerLookupError is already set to owner_not_configured or
    // the lookup failure by ownerUids(), so the response names it instead of
    // returning a bare 'missing' that looked identical to an old event.
    if (targets.length === 0) return { error: 'missing' };
    const shown = studentName.trim();
    const isRequest = messageType === 'request';
    const title = isRequest ? 'New project request' : 'New message';
    const body = shown ? `New message from ${shown}` : 'New message from a student';

    return {
      targetUids: targets,
      notification: { title, body, data },
      eventKey: `chat_message:${chatId}:${messageId}`,
      inApp: {
        type: isRequest ? 'request' : 'message',
        title,
        body,
        docId: `chat_${chatId}`,
        // Grouped: one row per conversation, so a busy chat never floods the
        // bell with one row per message.
        grouped: true,
        data,
      },
    };
  }

  if (senderRole === 'owner') {
    // The recipient of a chat is always the student the chat belongs to.
    const target = chatId;
    const title = 'New message';
    const body = 'New message from the project owner';

    return {
      targetUids: [target],
      notification: { title, body, data },
      eventKey: `chat_message:${chatId}:${messageId}`,
      inApp: {
        type: 'message',
        title,
        body,
        docId: `chat_${target}`,
        grouped: true,
        data,
      },
    };
  }

  return { error: 'denied' };
}

/** A new request must belong to the caller and have just been created. */
async function verifyNewRequest(
  caller: Caller,
  idToken: string,
  requestId: string,
): Promise<Verification> {
  if (!requestId || requestId.includes('/')) return { error: 'denied' };

  const doc = await readAsCaller(idToken, `requests/${requestId}`);
  if (doc.status !== 'ok') return { error: doc.status };

  if (doc.fields.uid !== caller.uid) return { error: 'denied' };
  if (!isFresh(doc.fields.createdAt)) return { error: 'denied' };

  const targets = await ownerUids();
  if (targets.length === 0) return { error: 'missing' };

  const title = 'New project request';
  const body = 'A student sent a new project request.';
  const data = { type: 'new_request', requestId };

  return {
    targetUids: targets,
    notification: { title, body, data },
    eventKey: `new_request:${requestId}`,
    inApp: {
      type: 'request',
      title,
      body,
      // Stable per request: re-submitting the same request cannot duplicate
      // the row.
      docId: `req_${requestId}`,
      grouped: false,
      data,
    },
  };
}

/**
 * Only the owner may claim a request update, and only for a request they have
 * just touched. The target is the student the request belongs to.
 */
async function verifyRequestUpdate(
  caller: Caller,
  idToken: string,
  requestId: string,
): Promise<Verification> {
  if (!isOwnerCaller(caller)) return { error: 'denied' };
  if (!requestId || requestId.includes('/')) return { error: 'denied' };

  const doc = await readAsCaller(idToken, `requests/${requestId}`);
  if (doc.status !== 'ok') return { error: doc.status };

  const fields = doc.fields;
  if (!isFresh(fields.statusUpdatedAt)) return { error: 'denied' };

  const target = fields.uid;
  if (typeof target !== 'string' || !target) return { error: 'missing' };

  const status = typeof fields.status === 'string' ? fields.status : '';
  const quoted = fields.quotedPrice;
  const hasPrice = typeof quoted === 'number' && Number.isFinite(quoted);
  // An explicit null means the owner CLEARED the quote. Absent means no quote
  // has ever been set, which is not the same event.
  const priceCleared = quoted === null;

  // The text says what actually changed, decided from the DOCUMENT rather than
  // from anything the client sent. A request that carries a quote reports the
  // quote; otherwise it reports the status.
  let type: NotificationType;
  let title: string;
  let body: string;
  if (hasPrice) {
    type = 'price';
    title = 'New price quote';
    body = 'You have a new price quote for your request.';
  } else if (priceCleared) {
    type = 'price';
    title = 'Price quote removed';
    body = 'The price quote on your request was removed.';
  } else if (STATUS_NAMES.has(status)) {
    type = 'status';
    title = 'Request update';
    body = `Your request is now ${status}.`;
  } else {
    type = 'status';
    title = 'Request update';
    body = 'Your request was updated.';
  }

  const data: Record<string, string> = { type: 'request_update', requestId, status };
  if (hasPrice) data.price = String(quoted);

  // One row per EVENT, not per request: every status change and every price
  // change deserves its own line in the history. The key is hashed into the
  // id, so a retried call can never produce a duplicate.
  const eventKey = `request_update:${requestId}:${status}:${String(quoted ?? '')}`;

  return {
    targetUids: [target],
    notification: { title, body, data },
    eventKey,
    inApp: {
      type,
      title,
      body,
      docId: `upd_${requestId}_${hashEventKey(eventKey)}`,
      grouped: false,
      data,
    },
  };
}

/** A short, stable, non-reversible id fragment for an event key. */
function hashEventKey(value: string): string {
  let h = 0x811c9dc5;
  for (let i = 0; i < value.length; i++) {
    h = (h ^ value.charCodeAt(i)) & 0xFFFFFFFF;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toString(16).padStart(8, '0');
}