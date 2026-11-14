// send-push — delivers one push notification to one recipient via FCM HTTP v1.
//
// Body: { type, recipientId?, callerIdToken, data? }
//
// PORTED FROM "Nellai Connect" (READ-ONLY reference, not modified). The
// message shape, the FCM v1 call and the token-pruning rule are that app's
// proven design. What is different here, and why:
//
//  1. NO title/body from the client. Nellai accepts caller-supplied text; this
//     app must not, because a compromised client could push arbitrary text to
//     any user. Every string is built here from a fixed template, and no
//     message text, request title or description is ever included.
//  2. No Firestore reads. The owner is resolved from OWNER_UIDS, so a push
//     cannot depend on Firestore being reachable or on a document existing yet.
//  3. Multiple tokens per recipient, because a user may have several devices.
//  4. A stable machine-readable `reason` on every response.
//
// AUTH: this app has no Supabase session and `verify_jwt = false`, so the
// function requires a FIREBASE ID token instead. That is what stops it being an
// open relay: the publishable key ships inside the app, so without this check
// anyone could push to any user id.

import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import {
  extractBearerToken,
  getOwnerEmails,
  getOwnerUids,
  isOwnerCaller,
  verifyFirebaseToken,
  type Caller,
} from '../_shared/firebase-auth.ts';
import { serviceAccessToken, FIREBASE_PROJECT_ID } from '../_shared/fcm.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const FCM_HOST = 'https://fcm.googleapis.com';
const MESSAGING_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

/** Must match the manifest meta-data AND the Dart channel id. */
const ANDROID_CHANNEL_ID = 'student_project_notifications';

const PUSH_TYPES = ['chat_message', 'new_request', 'request_status', 'price_quote', 'test'] as const;
type PushType = (typeof PUSH_TYPES)[number];

/** The six statuses the Firestore rules accept. Anything else is not echoed. */
const ALLOWED_STATUSES = new Set([
  'New', 'Discussing', 'Accepted', 'In progress', 'Delivered', 'Cancelled',
]);

/** Only these keys may reach the app in `data`, and only as short strings. */
const DATA_ALLOWLIST = new Set(['type', 'chatId', 'requestId', 'eventId']);
const MAX_DATA_VALUE = 128;

/** The test button gets its own, far smaller budget: 5 per hour. */
const TEST_LIMIT_PER_HOUR = 5;

const RATE_LIMIT_PER_MINUTE = 30;
const MAX_TOKENS_PER_SEND = 10;

type Reason =
  | 'sent' | 'noTokens' | 'tokenInvalid' | 'fcmRejected' | 'rateLimited'
  | 'authFailed' | 'ownerNotConfigured' | 'badInput'
  // The fcm_tokens table does not exist: supabase/fcm_tokens.sql was never run.
  | 'tableMissing'
  // Already delivered within the dedupe window.
  | 'duplicate';

function json(origin: string | null, body: Record<string, unknown>, status = 200): Response {
  const headers = corsHeaders(origin);
  headers.set('Content-Type', 'application/json');
  headers.set('Cache-Control', 'no-store');
  return new Response(JSON.stringify(body), { status, headers });
}

// ---------------------------------------------------------------------------
// Rate limiting and dedupe.
//
// KNOWN LIMITATION, documented rather than hidden: both maps live in the memory
// of ONE warm isolate. Supabase can run several instances of one function, so a
// determined caller can exceed the limit by spreading requests across instances,
// and the dedupe can see the same event twice. Making either exact needs shared
// state, which the free plan has no equivalent for. The blast radius is a few
// duplicate notifications; the client de-duplicates on screen.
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
  if (rateHits.size > 5000) rateHits.clear();
  return false;
}

/**
 * Event dedupe — CHANGED (Step 10).
 *
 * The key is the client's unique `eventId` (a chat message document id, or a
 * request id plus a status/price version). The MINUTE IS NOT PART OF THE KEY
 * any more: two different messages must never suppress each other, and the
 * previous `type:chatId:minute` key did exactly that when two people wrote in
 * the same chat within the same minute.
 *
 * `markSent` is called ONLY after a confirmed delivery. The earlier version
 * marked BEFORE sending, so a first attempt that failed had its own client
 * retry discarded as a duplicate — turning a transient network error into a
 * permanently lost notification.
 */
const seenEvents = new Map<string, number>();
const SEEN_TTL_MS = 2 * 60_000;

/** True when this exact event was already delivered successfully. */
function alreadySent(key: string): boolean {
  const now = Date.now();
  for (const [k, at] of seenEvents) {
    if (now - at > SEEN_TTL_MS) seenEvents.delete(k);
  }
  return seenEvents.has(key);
}

/** Records a delivery. Called only after `reason === 'sent'`. */
function markSent(key: string): void {
  seenEvents.set(key, Date.now());
  if (seenEvents.size > 4000) seenEvents.clear();
}

/** The separate, much smaller budget for the owner test button. */
const testHits = new Map<string, number[]>();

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

/**
 * True when a PostgREST error means the `fcm_tokens` TABLE does not exist.
 *
 * Postgres reports a missing relation as SQLSTATE 42P01, which is what happens
 * when supabase/fcm_tokens.sql has not been run yet. Reporting this as
 * `tableMissing` instead of a generic rejection is the difference between
 * "run the SQL" and a dead end.
 */
function isMissingTable(error: { code?: string; message?: string } | null): boolean {
  if (!error) return false;
  return error.code === '42P01' ||
    error.code === 'PGRST205' ||
    /does not exist|relation .* does not exist/i.test(error.message ?? '');
}

/**
 * FCM's own machine-readable error code, e.g. UNREGISTERED, INVALID_ARGUMENT,
 * THIRD_PARTY_AUTH_ERROR, SENDER_ID_MISMATCH.
 *
 * Only the CODE is returned. The full error body can echo the token or the
 * project, so the message is never passed through.
 */
function fcmErrorStatus(text: string): string | null {
  try {
    const parsed = JSON.parse(text) as {
      error?: { status?: string; details?: Array<{ errorCode?: string }> };
    };
    const details = parsed.error?.details ?? [];
    for (const detail of details) {
      if (detail.errorCode && /^[A-Z_]+$/.test(detail.errorCode)) {
        return detail.errorCode;
      }
    }
    const status = parsed.error?.status;
    if (status && /^[A-Z_]+$/.test(status)) return status;
  } catch {
    // A non-JSON body yields nothing, which is fine.
  }
  return null;
}

// ---------------------------------------------------------------------------
// Owner resolution
// ---------------------------------------------------------------------------

/** Owner uids from OWNER_UIDS, falling back to the email lookup helper. */
async function ownerUids(): Promise<string[]> {
  const direct = getOwnerUids();
  if (direct.length > 0) return direct;

  const emails = getOwnerEmails();
  if (emails.length === 0) return [];

  const uids: string[] = [];
  for (const email of emails) {
    try {
      const { lookupUidByEmail } = await import('../_shared/fcm.ts');
      const uid = await lookupUidByEmail(email);
      if (uid) uids.push(uid);
    } catch {
      // A lookup failure simply yields no uid; the caller reports
      // ownerNotConfigured rather than pretending it succeeded.
    }
  }
  return uids;
}

// ---------------------------------------------------------------------------
// Notification text — fixed templates only
// ---------------------------------------------------------------------------

/**
 * The title/body for a type.
 *
 * There is deliberately NO parameter for message text, a request title or a
 * description. The only variable is a status, and only after it has been
 * checked against the six values the rules allow.
 */
function textFor(type: PushType, data: Record<string, string>): { title: string; body: string } {
  switch (type) {
    case 'chat_message':
      return { title: 'New message', body: 'You have a new message' };
    case 'new_request':
      return { title: 'New project request', body: 'A student sent a new project request' };
    case 'request_status': {
      const status = data.status;
      if (status && ALLOWED_STATUSES.has(status)) {
        return { title: 'Request update', body: `Your request is now ${status}` };
      }
      return { title: 'Request update', body: 'Your request was updated' };
    }
    case 'price_quote':
      return { title: 'New price quote', body: 'You have a new price quote' };
    case 'test':
      return { title: 'Student Project App', body: 'Notifications are working on this device' };
  }
}

/** `status` is server-derived in practice; it is allow-listed here as well. */
function buildData(type: PushType, raw: unknown): Record<string, string> {
  const out: Record<string, string> = { type };
  if (!raw || typeof raw !== 'object') return out;

  for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
    if (!DATA_ALLOWLIST.has(key)) continue;
    if (typeof value !== 'string') continue;
    const trimmed = value.trim();
    if (!trimmed || trimmed.length > MAX_DATA_VALUE) continue;
    out[key] = trimmed;
  }

  // The status is taken from the TYPE that the server already validated, never
  // from client free text, and only when it is one of the six allowed values.
  // `raw` is a decoded JSON value, so it is typed `unknown`-ish; narrow it
  // explicitly before reading a property off it.
  const rawRecord = raw as Record<string, unknown>;
  if (type === 'request_status' && typeof rawRecord.status === 'string') {
    const status = rawRecord.status.trim();
    if (ALLOWED_STATUSES.has(status) && status.length <= MAX_DATA_VALUE) {
      out.status = status;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// FCM
// ---------------------------------------------------------------------------

/**
 * True only when FCM says THIS token is permanently dead.
 *
 * 401/403 means our service account is wrong and 429 means quota. Neither says
 * anything about the recipient's token, so a row must NEVER be deleted on those:
 * doing so would silently stop push for a perfectly healthy user.
 */
function isUnregisteredToken(status: number, text: string): boolean {
  if (status === 404) return true;
  return text.includes('UNREGISTERED') ||
    text.includes('registration-token-not-registered') ||
    text.includes('Requested entity was not found');
}

function admin() {
  return createClient(
    Deno.env.get('SUPABASE_URL') ?? '',
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
}

interface SendOutcome {
  sent: number;
  failed: number;
  deadTokens: string[];
  sawRejection: boolean;
  /** FCM's own error code, e.g. UNREGISTERED. Status only, never the body. */
  fcmStatus: string | null;
  /** FCM's HTTP status, e.g. 400 or 404. */
  httpStatus: number | null;
}

async function sendToTokens(
  tokens: string[],
  title: string,
  body: string,
  data: Record<string, string>,
): Promise<SendOutcome> {
  const outcome: SendOutcome = {
    sent: 0, failed: 0, deadTokens: [], sawRejection: false,
    fcmStatus: null, httpStatus: null,
  };
  if (tokens.length === 0) return outcome;

  // `serviceAccessToken` resolves to a CachedToken OBJECT, not a string. This
  // must be destructured: interpolating the object itself stringifies it to
  // "[object Object]" and FCM rejects every send with 401 UNAUTHENTICATED.
  const { accessToken } = await serviceAccessToken(MESSAGING_SCOPE);

  for (const token of tokens) {
    // The Nellai shape: token + notification + data + android + webpush.
    //
    // priority uses the DOCUMENTED enum value from the FCM v1 REST reference
    // (AndroidMessagePriority: NORMAL | HIGH). An earlier version of this file
    // sent lowercase 'high' on the assumption it was required; that was wrong
    // and the documented value is what belongs here. If a delivery still fails,
    // `fcmStatus` in the response carries FCM's own error code so the real
    // cause is visible instead of guessed at.
    const message = {
      token,
      notification: { title, body },
      data,
      android: {
        priority: 'HIGH',
        notification: { channel_id: ANDROID_CHANNEL_ID },
      },
      webpush: {
        headers: { Urgency: 'high' },
      },
    };

    try {
      const res = await fetch(
        `${FCM_HOST}/v1/projects/${FIREBASE_PROJECT_ID}/messages:send`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${accessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ message }),
        },
      );

      if (res.ok) {
        outcome.sent++;
        continue;
      }

      outcome.failed++;
      outcome.sawRejection = true;

      const text = await res.text();
      // Only the STATUS and FCM's own error CODE are logged and returned. The
      // body can echo the token, so it is never written to the log.
      outcome.httpStatus = res.status;
      outcome.fcmStatus = fcmErrorStatus(text);
      console.log(
        `send-push: FCM http=${res.status} code=${outcome.fcmStatus ?? 'unknown'}`,
      );

      if (isUnregisteredToken(res.status, text)) {
        outcome.deadTokens.push(token);
      }
    } catch {
      // A transport failure is not evidence the token is dead.
      outcome.failed++;
    }
  }

  return outcome;
}

async function pruneTokens(tokens: string[]): Promise<number> {
  if (tokens.length === 0) return 0;
  const supabase = admin();
  const { error } = await supabase.from('fcm_tokens').delete().in('token', tokens);
  if (error) {
    console.log('send-push: prune failed');
    return 0;
  }
  console.log(`send-push: pruned reason=tokenInvalid count=${tokens.length}`);
  return tokens.length;
}

// ---------------------------------------------------------------------------

Deno.serve(async (req: Request) => {
  const origin = req.headers.get('origin');
  const preflight = handleCors(req);
  if (preflight) return preflight;

  if (!isOriginAllowed(origin)) {
    return json(origin, { ok: false, reason: 'originNotAllowed', tokens: 0, sent: 0, failed: 0 }, 403);
  }
  if (req.method !== 'POST') {
    return json(origin, { ok: false, reason: 'badInput', tokens: 0, sent: 0, failed: 0 }, 405);
  }

  let body: {
    type?: unknown;
    recipientId?: unknown;
    callerIdToken?: unknown;
    data?: unknown;
  };
  try {
    body = await req.json();
  } catch {
    return json(origin, { ok: false, reason: 'badInput', tokens: 0, sent: 0, failed: 0 }, 400);
  }

  const type = body.type as PushType;
  if (!type || !(PUSH_TYPES as readonly string[]).includes(type)) {
    return json(origin, { ok: false, reason: 'badInput', tokens: 0, sent: 0, failed: 0 }, 400);
  }

  const callerIdToken =
    (typeof body.callerIdToken === 'string' && body.callerIdToken) ||
    extractBearerToken(req) || '';

  let caller: Caller;
  try {
    caller = await verifyFirebaseToken(callerIdToken);
  } catch {
    return json(origin, { ok: false, reason: 'authFailed', tokens: 0, sent: 0, failed: 0 }, 401);
  }

  // The owner test button has its own, much smaller budget.
  if (type === 'test') {
    if (testRateLimited(caller.uid)) {
      return json(origin, {
        ok: false, reason: 'rateLimited', tokens: 0, sent: 0, failed: 0,
      }, 429);
    }
  } else if (rateLimited(caller.uid)) {
    return json(origin, {
      ok: false, reason: 'rateLimited', tokens: 0, sent: 0, failed: 0,
    }, 429);
  }

  const data = buildData(type, body.data);
  const { title, body: text } = textFor(type, data as Record<string, string>);

  // ---- who receives it ------------------------------------------------
  const callerIsOwner = isOwnerCaller(caller);
  let targets: string[] = [];
  let recipientIsOwner = false;

  if (type === 'test') {
    // Always the caller's own devices. No recipient parameter is honoured.
    targets = [caller.uid];
  } else if (callerIsOwner) {
    // An owner may name a recipient.
    const recipient = typeof body.recipientId === 'string' ? body.recipientId.trim() : '';
    if (!recipient || recipient.length > 128) {
      return json(origin, { ok: false, reason: 'badInput', tokens: 0, sent: 0, failed: 0 }, 400);
    }
    targets = [recipient];
  } else {
    // A STUDENT CANNOT CHOOSE A RECIPIENT. The owner is forced, and any
    // recipientId the client sent is ignored rather than trusted.
    const owners = await ownerUids();
    if (owners.length === 0) {
      console.log('send-push: reason=ownerNotConfigured');
      return json(origin, {
        ok: false,
        reason: 'ownerNotConfigured',
        // Never the uid itself, only whether one resolved.
        ownerResolved: false,
        ownerTokenRows: 0,
        tokens: 0,
        sent: 0,
        failed: 0,
      }, 200);
    }
    targets = owners;
    recipientIsOwner = true;
  }

  // Never notify the caller about their own action (except the test button,
  // whose entire purpose is to notify the caller).
  if (type !== 'test') {
    targets = targets.filter((uid) => uid !== caller.uid);
  }

  // ---- dedupe: already DELIVERED, so a retry after a failure still runs --
  const eventId = data.eventId ?? `${data.requestId ?? data.chatId ?? 'none'}`;
  const dedupeKey = `${type}:${eventId}`;
  if (alreadySent(dedupeKey)) {
    console.log(`send-push: reason=duplicate type=${type}`);
    return json(origin, {
      ok: true, reason: 'duplicate', tokens: 0, sent: 0, failed: 0,
      ownerResolved: targets.length > 0,
      ownerTokenRows: 0,
    }, 200);
  }

  // ---- token lookup ---------------------------------------------------
  const supabase = admin();
  const { data: rows, error: lookupError } = await supabase
    .from('fcm_tokens')
    .select('token')
    .in('user_id', targets)
    .order('updated_at', { ascending: false })
    .limit(MAX_TOKENS_PER_SEND);

  if (lookupError) {
    // Distinguish "the table was never created" from every other lookup
    // failure, because those need completely different fixes.
    if (isMissingTable(lookupError)) {
      console.log('send-push: reason=tableMissing');
      return json(origin, {
        ok: false, reason: 'tableMissing', tokens: 0, sent: 0, failed: 0,
        ownerResolved: targets.length > 0, ownerTokenRows: 0,
      }, 200);
    }
    console.log('send-push: token lookup failed');
    return json(origin, {
      ok: false, reason: 'fcmRejected', tokens: 0, sent: 0, failed: 0,
      ownerResolved: targets.length > 0, ownerTokenRows: 0,
    }, 200);
  }

  const tokens = (rows ?? [])
    .map((r: { token: string }) => r.token)
    .filter((t: string) => typeof t === 'string' && t.length > 0);

  // How many token rows the OWNER has. A count, never a uid or a token.
  const ownerTokenRows = recipientIsOwner ? tokens.length : 0;

  if (targets.length === 0) {
    console.log('send-push: reason=noTokens recipients=0');
    return json(origin, {
      ok: true, reason: 'noTokens', tokens: 0, sent: 0, failed: 0,
      ownerResolved: true, ownerTokenRows: 0,
    }, 200);
  }

  if (tokens.length === 0) {
    console.log(`send-push: reason=noTokens rows=${tokens.length}`);
    return json(origin, {
      ok: true, reason: 'noTokens', tokens: 0, sent: 0, failed: 0,
      ownerResolved: targets.length > 0, ownerTokenRows,
    }, 200);
  }

  // ---- send -----------------------------------------------------------
  let sent = 0;
  let failed = 0;
  let fcmStatus: string | null = null;
  let httpStatus: number | null = null;
  const dead: string[] = [];

  try {
    const outcome = await sendToTokens(tokens, title, text, data);
    sent = outcome.sent;
    failed = outcome.failed;
    fcmStatus = outcome.fcmStatus;
    httpStatus = outcome.httpStatus;
    dead.push(...outcome.deadTokens);
  } catch {
    console.log('send-push: token minting failed');
    return json(origin, {
      ok: false, reason: 'fcmRejected', tokens: tokens.length, sent: 0, failed: 0,
      ownerResolved: targets.length > 0, ownerTokenRows, fcmStatus: null,
    }, 200);
  }

  const pruned = await pruneTokens(dead);

  const reason: Reason =
    sent > 0 ? 'sent'
      : dead.length > 0 ? 'tokenInvalid'
        : 'fcmRejected';

  // Marked ONLY now, after a confirmed send. A failure or noTokens leaves the
  // event unmarked so the client's retry is not swallowed as a duplicate.
  if (reason === 'sent') markSent(dedupeKey);

  // Only status and reason are logged. Never a token, uid or message content.
  console.log(`send-push: reason=${reason} tokens=${tokens.length} sent=${sent} failed=${failed}`);

  return json(origin, {
    ok: sent > 0,
    reason,
    tokens: tokens.length,
    sent,
    failed,
    pruned,
    ownerResolved: targets.length > 0,
    ownerTokenRows,
    // FCM's own error code and HTTP status, so a rejection can be diagnosed
    // without guessing. Status strings only, never the error body.
    fcmStatus,
    fcmHttpStatus: httpStatus,
  }, 200);
});