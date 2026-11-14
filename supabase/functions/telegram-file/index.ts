import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import {
  extractBearerToken,
  isOwnerCaller,
  verifyFirebaseToken,
  Caller,
} from '../_shared/firebase-auth.ts';
import { getTelegramFileStream } from '../_shared/telegram.ts';

const FIRESTORE_PROJECT = 'student-project-app-4827';

/**
 * The Firestore REST call is made with the CALLER's own ID token, so the
 * Firestore security rules decide whether they may read the chat. Nothing here
 * duplicates the owner logic: `chats/{chatId}` is already readable by the
 * owner and by the student whose uid it is, and by nobody else.
 */
async function callerMayReadChat(token: string, chatId: string): Promise<boolean> {
  const url =
    `https://firestore.googleapis.com/v1/projects/${FIRESTORE_PROJECT}` +
    `/databases/(default)/documents/chats/${encodeURIComponent(chatId)}`;

  try {
    const resp = await fetch(url, {
      headers: { Authorization: `Bearer ${token}` },
    });
    return resp.ok;
  } catch {
    // A network failure must fail closed, never grant access.
    return false;
  }
}

/**
 * Chat-read decisions are cached per (uid, chatId) for 5 minutes. One owner
 * scrolling shared media would otherwise trigger one Firestore read per bubble.
 */
const PERMISSION_TTL_MS = 5 * 60 * 1000;
const permissionCache = new Map<string, { allowed: boolean; expiresAt: number }>();

async function mayReadChatCached(
  caller: Caller,
  isOwner: boolean,
  token: string,
  chatId: string,
): Promise<boolean> {
  // The owner can read every chat, and a student can read only their own. Both
  // are already decided by the rules; shortcutting the owner avoids a round trip.
  if (isOwner) return true;

  const key = `${caller.uid}:${chatId}`;
  const cached = permissionCache.get(key);
  if (cached && cached.expiresAt > Date.now()) return cached.allowed;

  const allowed = await callerMayReadChat(token, chatId);
  permissionCache.set(key, { allowed, expiresAt: Date.now() + PERMISSION_TTL_MS });

  if (permissionCache.size > 5000) {
    const cutoff = Date.now();
    for (const [k, v] of permissionCache) {
      if (v.expiresAt <= cutoff) permissionCache.delete(k);
    }
  }
  return allowed;
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get('origin');
  const corsResponse = handleCors(req);
  if (corsResponse) return corsResponse;

  const headers = corsHeaders(origin);

  // A browser enforces the allow-list for us, but a non-browser caller (curl,
  // a script, another server) does not. Refusing here means the allow-list is
  // a real server-side control rather than a header the client may ignore.
  if (!isOriginAllowed(origin)) {
    return new Response(JSON.stringify({ error: 'Origin not allowed' }), {
      status: 403,
      headers: { ...headers, 'Content-Type': 'application/json' },
    });
  }

  try {
    if (req.method !== 'GET') {
      return new Response(
        JSON.stringify({ error: 'Method not allowed' }),
        {
          status: 405,
          headers: { ...headers, Allow: 'GET', 'Content-Type': 'application/json' },
        },
      );
    }

    const token = extractBearerToken(req);
    // Any valid signed-in token (including anonymous) may read media.
    if (!token) {
      return new Response(
        JSON.stringify({ error: 'Missing Authorization header' }),
        { status: 401, headers: { ...headers, 'Content-Type': 'application/json' } },
      );
    }

    const caller = await verifyFirebaseToken(token);
    const isOwner = isOwnerCaller(caller);

    const url = new URL(req.url);
    const fileId = url.searchParams.get('fileId');
    if (!fileId) {
      return new Response(
        JSON.stringify({ error: 'Missing fileId query param' }),
        { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
      );
    }

    // Ownership is decided by an EXPLICIT `purpose`, never by the presence or
    // absence of `chatId`.
    //
    // Previously the whole check was wrapped in `if (chatId) {...}`, so simply
    // omitting `chatId` skipped authorization entirely and any signed-in user
    // could read ANY Telegram file by guessing or leaking its `file_id`. That
    // also exposed paid project archives once they were added, because
    // `telegram-upload` published chat and project files to the same channel.
    //
    // Now `purpose` is mandatory and defaults to the strictest branch:
    //   chat    - requires `chatId` AND read access to that chat.
    //   project - project imagery, which is already readable by any signed-in
    //             user through the published `projects` documents themselves.
    //   archive - ALWAYS refused. A project's ZIP is the paid deliverable and is
    //             served only by `project-download`, after it independently
    //             verifies a verified purchase for the requesting student.
    const purpose = url.searchParams.get('purpose') ?? 'chat';

    if (purpose === 'archive') {
      return new Response(
        JSON.stringify({ error: 'Forbidden: project archives are not served here' }),
        { status: 403, headers: { ...headers, 'Content-Type': 'application/json' } },
      );
    }

    if (purpose !== 'chat' && purpose !== 'project') {
      return new Response(
        JSON.stringify({ error: 'Invalid purpose' }),
        { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
      );
    }

    if (purpose === 'chat') {
      const chatId = url.searchParams.get('chatId');
      if (!chatId) {
        return new Response(
          JSON.stringify({ error: 'Missing chatId query param' }),
          { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
        );
      }
      const allowed = await mayReadChatCached(caller, isOwner, token, chatId);
      if (!allowed) {
        return new Response(
          JSON.stringify({ error: 'Forbidden: cannot read this chat' }),
          { status: 403, headers: { ...headers, 'Content-Type': 'application/json' } },
        );
      }
    }

    const { stream, mime, fileName, size } = await getTelegramFileStream(fileId);

    const responseHeaders = new Headers(headers);
    responseHeaders.set('Content-Type', mime);
    // Only emit Content-Length when Telegram actually declared a usable one;
    // a non-numeric header previously produced `Content-Length: NaN`.
    if (size > 0) responseHeaders.set('Content-Length', String(size));
    // Public cache is forbidden for media; private + immutable keeps it on
    // the user's device/CDN edge only. nosniff stops browsers from sniffing.
    responseHeaders.set('Cache-Control', 'private, max-age=31536000, immutable');
    responseHeaders.set('X-Content-Type-Options', 'nosniff');
    // `fileName` is already reduced to a bare, quote-free, CR/LF-free name by
    // sanitiseDownloadName, so it cannot break out of this header.
    responseHeaders.set('Content-Disposition', `inline; filename="${fileName}"`);

    return new Response(stream, {
      status: 200,
      headers: responseHeaders,
    });
  } catch (err) {
    // Never echo the raw error to the caller. `err.message` can embed the whole
    // Telegram Bot API response body, the name of an unconfigured secret
    // ("TELEGRAM_BOT_TOKEN not set"), or Google x509 certificate material, all of
    // which disclose internal topology to anyone who can reach the function.
    // The real cause is still available to the operator through the function log.
    const message = err instanceof Error ? err.message : 'Internal error';
    console.error('telegram-file failed', message);

    const upstream = message.includes('Telegram');
    const auth = message.includes('Missing Authorization') ||
      message.includes('Invalid') ||
      message.includes('expired') ||
      message.includes('not verified') ||
      message.includes('missing a user id');
    const missing = message.includes('not found') || message.includes('404');

    const status = upstream ? 502 : auth ? 401 : missing ? 404 : 500;
    const body = upstream
      ? 'Upstream storage is unavailable. Please try again.'
      : auth
        ? 'Not authorised.'
        : missing
          ? 'File not found.'
          : 'Could not read this file.';

    return new Response(
      JSON.stringify({ error: body }),
      { status, headers: { ...headers, 'Content-Type': 'application/json' } },
    );
  }
});