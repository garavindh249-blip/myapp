/**
 * Create the automatic seller reply for a project enquiry — exactly once.
 *
 * Contract:
 *   POST /functions/v1/project-auto-reply
 *   Authorization: Bearer <Firebase ID token>
 *   Body: { chatId, messageId, projectId }
 *
 * WHY THIS IS A BACKEND CALL AND NOT A CLIENT TIMER
 *
 *   The reply must appear in the conversation the student is looking at, and it
 *   must appear EXACTLY ONCE per project enquiry. A client-side delay would
 *   satisfy neither: it would not fire at all if the app were backgrounded or
 *   killed between sending and replying, and it would fire again on every
 *   launch, every retry and every device that had the chat open. This function
 *   is triggered by the client AFTER the message is durably persisted, and the
 *   "exactly once" guarantee comes from the backend, not from the caller.
 *
 * IDEMPOTENCY — the reason this is subtle
 *
 *   The reply is written at a DETERMINISTIC document id derived from the
 *   project, not from a random push id:
 *
 *       chats/{chatId}/messages/autoBuy_{projectId}
 *
 *   That single choice is what makes every duplicate path collapse into a no-op:
 *   a retried call, a second device with the chat open, an app restart that
 *   re-triggers, and Razorpay/webhook-style redelivery all target the same id,
 *   and a `create` on an existing id fails rather than appending. The student
 *   can therefore never end up with two "Pay to Claim" cards.
 *
 *   Independently, the function first checks whether the triggering message is
 *   the FIRST student message about this project in this chat. A reply to a
 *   later message about the same project does not produce a second auto-reply.
 *
 * The reply is written with the SERVICE ACCOUNT, which is also why the client
 * cannot produce one: firestore.rules accepts only `senderRole` 'student' or
 * 'owner' from a client, so the literal 'system' is unreachable from any SDK.
 */

import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import { extractBearerToken, verifyFirebaseToken } from '../_shared/firebase-auth.ts';
import { commit, getDoc, increment, PreconditionFailedError } from '../_shared/firestore-admin.ts';
import { notifyPush } from '../_shared/notify.ts';

const FIRESTORE_PROJECT = 'student-project-app-4827';
const BASE = `https://firestore.googleapis.com/v1/projects/${FIRESTORE_PROJECT}/databases/(default)/documents`;

/** The exact wording required by the product spec. */
const AUTO_REPLY_TEXT =
  'Thank you for your interest! To get this project, please complete the payment below.';

/** Firestore rules cap message text at 1000 characters. */
const MAX_TEXT = 1000;

const RATE_LIMIT_PER_MINUTE = 30;
const rateLog = new Map<string, number[]>();
const RATE_WINDOW_MS = 60_000;

function rateLimited(uid: string): boolean {
  const now = Date.now();
  const cutoff = now - RATE_WINDOW_MS;
  const hits = (rateLog.get(uid) ?? []).filter((t) => t > cutoff);
  if (hits.length >= RATE_LIMIT_PER_MINUTE) {
    rateLog.set(uid, hits);
    return true;
  }
  hits.push(now);
  rateLog.set(uid, hits);
  if (rateLog.size > 5000) {
    for (const [key, times] of rateLog) {
      if (!times.some((t) => t > cutoff)) rateLog.delete(key);
    }
  }
  return false;
}

function json(body: unknown, status: number, headers: Headers): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...Object.fromEntries(headers), 'Content-Type': 'application/json' },
  });
}

function decodeValue(value: any): unknown {
  if (value === null || value === undefined) return null;
  if ('nullValue' in value) return null;
  if ('stringValue' in value) return value.stringValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return value.doubleValue;
  if ('timestampValue' in value) return new Date(value.timestampValue);
  if ('mapValue' in value) return decodeFields(value.mapValue);
  if ('arrayValue' in value) {
    return (value.arrayValue?.values ?? []).map(decodeValue);
  }
  return null;
}

function decodeFields(resource: any): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(resource?.fields ?? {})) {
    out[key] = decodeValue(value);
  }
  return out;
}

/** Deterministic reply id — the whole idempotency story. */
function autoReplyId(projectId: string): string {
  return `autoBuy_${projectId.replace(/[^A-Za-z0-9_-]/g, '_').slice(0, 120)}`;
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get('origin');
  const corsResponse = handleCors(req);
  if (corsResponse) return corsResponse;

  const headers = corsHeaders(origin);
  if (!isOriginAllowed(origin)) {
    return json({ error: 'Origin not allowed' }, 403, headers);
  }

  if (req.method !== 'POST') {
    return new Response(
      JSON.stringify({ error: 'Method not allowed' }),
      {
        status: 405,
        headers: {
          ...Object.fromEntries(headers),
          Allow: 'POST',
          'Content-Type': 'application/json',
        },
      },
    );
  }

  try {
    const token = extractBearerToken(req);
    if (!token) return json({ error: 'Missing Authorization header' }, 401, headers);

    const caller = await verifyFirebaseToken(token);

    const raw = await req.json().catch(() => null);
    const chatId = typeof raw?.chatId === 'string' ? raw.chatId.trim() : '';
    const messageId = typeof raw?.messageId === 'string' ? raw.messageId.trim() : '';
    const projectId = typeof raw?.projectId === 'string' ? raw.projectId.trim() : '';

    if (!chatId || !messageId || !projectId) {
      return json({ error: 'Missing chatId, messageId or projectId' }, 400, headers);
    }
    if (chatId.includes('/') || messageId.includes('/') || projectId.includes('/')) {
      return json({ error: 'Invalid identifier' }, 400, headers);
    }
    // chatId IS the student's uid throughout this app. Enforcing it here means a
    // client cannot ask for an auto-reply to be injected into someone else's
    // conversation.
    if (chatId !== caller.uid) {
      return json({ error: 'Not your chat' }, 403, headers);
    }
    if (rateLimited(caller.uid)) {
      return json({ error: 'Too many requests' }, 429, headers);
    }

    // Step 1: the triggering message must really exist (if not a Buy flow), and
    // really be this student's. For Buy flows, the messageId starts with "buy_"
    // and we skip the message validation since no message was sent yet.
    const isBuyFlow = messageId.startsWith('buy_');
    console.log(`project-auto-reply: isBuyFlow=${isBuyFlow}, chatId=${chatId}, caller.uid=${caller.uid}, messageId=${messageId}, projectId=${projectId}`);
    
    if (!isBuyFlow) {
      console.log(`project-auto-reply: Fetching message ${messageId} for validation`);
      const msgResp = await fetch(
        `${BASE}/chats/${encodeURIComponent(chatId)}/messages/${encodeURIComponent(messageId)}`,
        { headers: { Authorization: `Bearer ${token}` } },
      );
      if (!msgResp.ok) {
        console.log(`project-auto-reply: Message ${messageId} not found, status=${msgResp.status}`);
        return json({ error: 'Message not found' }, 404, headers);
      }
      // `decodeFields` expects the DOCUMENT and reads `.fields` itself, so the
      // raw body is passed straight through. Passing `body.fields` made it look
      // one level too deep: it decoded an empty map, `senderUid` became
      // undefined, and every genuine project message was rejected with the
      // 403 "Message does not belong to you".
      const message = decodeFields(await msgResp.json());
      console.log(`project-auto-reply: Message found, senderUid=${message.senderUid}, senderRole=${message.senderRole}, projectRef=${message.project ? 'exists' : 'missing'}`);

      // AUTHORIZATION. The trigger may only ever be the caller's OWN message.
      // This is the hard 403 and it is the security boundary between students.
      if (message.senderUid !== caller.uid) {
        console.log(`project-auto-reply: Message ownership mismatch: expected uid=${caller.uid}, got uid=${message.senderUid}`);
        return json({ error: 'Message does not belong to you' }, 403, headers);
      }

      // A message that is the caller's own but is NOT a student message (an
      // owner reply, or a system reply) must never trigger a payment prompt.
      // This is a soft "nothing to do", NOT a 403: the caller did nothing
      // wrong, and returning an authorization error for their own message was a
      // false failure that surfaced to the user as a broken send.
      if (message.senderRole !== 'student') {
        console.log(`project-auto-reply: Own message is not a student message (role=${message.senderRole}); skipping`);
        return json({ ok: true, created: false, reason: 'notAProjectMessage' }, 200, headers);
      }

      // Step 2: only a message that is actually ABOUT this project qualifies.
      // Without this, a student typing "hi" would trigger a payment prompt.
      const projectRef = message.project as Record<string, unknown> | null;
      if (!projectRef || projectRef.id !== projectId) {
        console.log(`project-auto-reply: Not a project message or project mismatch: projectRef.id=${projectRef?.id}, expected=${projectId}`);
        return json({ ok: true, created: false, reason: 'notAProjectMessage' }, 200, headers);
      }
    } else {
      console.log(`project-auto-reply: Buy flow detected, skipping message validation`);
    }
    // For Buy flows, we trust the projectId from the request since it came
    // directly from the Buy button click.

    // Step 3: the reply must not already exist. Checked first so the common
    // retry case is a cheap read rather than a failed commit.
    const replyId = autoReplyId(projectId);
    console.log(`project-auto-reply: Checking if reply ${replyId} already exists`);
    const existing = await getDoc(`chats/${chatId}/messages/${replyId}`);
    if (existing.exists) {
      console.log(`project-auto-reply: Reply ${replyId} already exists, returning alreadyReplied`);
      return json(
        { ok: true, created: false, reason: 'alreadyReplied', messageId: replyId },
        200,
        headers,
      );
    } else {
      console.log(`project-auto-reply: Reply ${replyId} does not exist, will create`);
    }

    // Step 4: is this the FIRST student message about this project? If the
    // student sends a second enquiry for the same project, the existing reply
    // above already covers it — but if the reply document was somehow removed,
    // this check still prevents a second one appearing.
    // 
    // For Buy flows, we skip this check since no message was sent.
    if (!isBuyFlow) {
      const listResp = await fetch(
        `${BASE}/chats/${encodeURIComponent(chatId)}/messages` +
          `?mask.fieldPaths=project.id&mask.fieldPaths=senderRole&pageSize=200`,
        { headers: { Authorization: `Bearer ${token}` } },
      );
      let firstProjectMessageId: string | null = null;
      if (listResp.ok) {
        const listBody = await listResp.json();
        const docs = listBody?.documents ?? [];
        // The collection is ordered by createdAt ascending, so the earliest
        // qualifying student message about this project is the first.
        for (const doc of docs) {
          // Same document-vs-fields distinction as above: pass the whole doc.
          const fields = decodeFields(doc);
          const ref = fields.project as Record<string, unknown> | null;
          if (
            fields.senderRole === 'student' &&
            ref &&
            ref.id === projectId
          ) {
            firstProjectMessageId = doc.name.split('/').pop() ?? null;
            break;
          }
        }
      }

      if (firstProjectMessageId && firstProjectMessageId !== messageId) {
        return json(
          { ok: true, created: false, reason: 'notFirstMessage' },
          200,
          headers,
        );
      }
    }

    // Step 5: collect the project metadata the ZIP card needs, then write the
    // reply and bump the student's unread counter in ONE atomic commit, using
    // the service account.
    //
    // The message is created at a DETERMINISTIC id, so a concurrent duplicate
    // loses the `exists: false` precondition and is rejected. That is the
    // server-side guarantee; the caller is not trusted to be the only one.
    //
    // The title/price are read HERE, with the service account, because a Buy is
    // a student's very FIRST action: no chat document (and therefore no
    // `lastProject`) exists yet, so "Pay to Claim" would otherwise render
    // without the project name or price.
    const projectSnap = await getDoc(`projects/${projectId}`);
    const projectData = projectSnap.exists ? projectSnap.data : {};
    const cover = (projectData.coverImage ?? null) as Record<string, unknown> | null;
    const cardProject = {
      id: projectId,
      title:
        typeof projectData.title === 'string' && projectData.title.length > 0
          ? projectData.title
          : 'this project',
      price: typeof projectData.price === 'number' ? projectData.price : 0,
      thumbFileId:
        typeof cover?.thumbFileId === 'string'
          ? cover.thumbFileId
          : typeof cover?.fileId === 'string'
            ? cover.fileId
            : '',
    };

    const now = new Date();
    try {
      await commit([
        {
          path: `chats/${chatId}/messages/${replyId}`,
          fields: {
            senderUid: 'system',
            senderRole: 'system',
            type: 'system',
            text: AUTO_REPLY_TEXT.slice(0, MAX_TEXT),
            readByOther: false,
            createdAt: now,
            projectId,
            // A self-contained copy of the card metadata, so the message renders
            // correctly even if the chat document is later changed.
            project: cardProject,
          },
          createIfMissing: true,
        },
        {
          path: `chats/${chatId}`,
          fields: {
            // Written so a chat created by this function (a Buy before any
            // message) is still a well-formed chat document for the owner's
            // inbox, where `studentUid` is the chat's identity.
            studentUid: chatId,
            lastMessageText: AUTO_REPLY_TEXT.slice(0, 200),
            lastMessageAt: now,
            lastSenderRole: 'owner',
            // The "Pay to Claim" card reads the price from here.
            lastProject: cardProject,
            // `increment(...)`, NOT `{ increment: 1 }`: only the tagged helper
            // is emitted as a Firestore server-side transform. A plain object
            // was encoded as a nested map and never raised the counter.
            unreadForStudent: increment(1),
            // `increment(0)`: guarantees `unreadForOwner` EXISTS on the created
            // document. Without it a Buy-first chat was missing the field, and
            // the chat update rule's `resource.data.unreadForOwner` read ERRORS
            // on an absent field — denying every later student write on that
            // chat (message send, mark-read, Edit Profile). A zero increment
            // creates it as 0 when absent and is a no-op when it already exists,
            // so an existing count is never clobbered.
            unreadForOwner: increment(0),
            updatedAt: now,
          },
          // Merge without precondition — works for both new and existing chats.
          mergeWithoutPrecondition: true,
        },
      ]);
    } catch (err) {
      if (err instanceof PreconditionFailedError) {
        // Confirm this really was a lost create race rather than a genuine
        // failure. If the deterministic reply now exists, another caller won
        // and this is the desired end state; if it does NOT, something is wrong
        // and it must not be reported to the student as success.
        const confirmed = await getDoc(`chats/${chatId}/messages/${replyId}`);
        if (confirmed.exists) {
          return json(
            { ok: true, created: false, reason: 'alreadyReplied', messageId: replyId },
            200,
            headers,
          );
        }
        throw err;
      }
      throw err;
    }

    // Tell the owner's in-app bell. Best effort and fire-and-forget: a failed
    // notification must never undo a correctly created reply, so this is
    // explicitly not allowed to throw into the path above.
    try {
      await notifyPush('chat_message', chatId, replyId, 'system');
    } catch {
      // Ignored on purpose.
    }

    return json({ ok: true, created: true, messageId: replyId }, 200, headers);
  } catch (err) {
    const message = err instanceof Error ? err.message : '';
    if (message.includes('Missing Authorization') || message.includes('Invalid') ||
        message.includes('expired') || message.includes('not verified')) {
      return json({ error: 'Not authorised' }, 401, headers);
    }
    console.error('project-auto-reply failed', message);
    return json({ error: 'Could not send the automatic reply' }, 500, headers);
  }
});
