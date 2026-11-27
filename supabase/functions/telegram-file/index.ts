import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import {
  extractBearerToken,
  isOwnerCaller,
  verifyFirebaseToken,
  Caller,
} from '../_shared/firebase-auth.ts';
import { getDoc } from '../_shared/firestore-admin.ts';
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

function isNonEmptyString(value: unknown): value is string {
  return typeof value === 'string' && value.length > 0;
}

function imageContainsFileId(value: unknown, fileId: string): boolean {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return false;
  }
  const map = value as Record<string, unknown>;
  return map['fileId'] === fileId || map['thumbFileId'] === fileId;
}

function imageListContainsFileId(value: unknown, fileId: string): boolean {
  if (!Array.isArray(value)) return false;
  return value.some((entry) => imageContainsFileId(entry, fileId));
}

/**
 * Public project media is readable by guests because the published project
 * document is already public. Before streaming, confirm the requested fileId is
 * actually referenced by that published project's public image fields. This
 * prevents using `purpose=project` as a generic unauthenticated tunnel for
 * chat media or paid archive file IDs.
 */
async function isPublicProjectImageFile(
  projectId: string,
  fileId: string,
  getDocFn: TelegramFileDeps['getDoc'],
): Promise<boolean> {
  const snap = await getDocFn(`projects/${projectId}`);
  if (!snap.exists) return false;

  const data = snap.data;
  if (data['published'] !== true) return false;

  if (imageContainsFileId(data['homeImage'], fileId)) return true;
  if (imageListContainsFileId(data['images'], fileId)) return true;
  if (imageListContainsFileId(data['previewImages'], fileId)) return true;
  return false;
}

export interface TelegramFileDeps {
  extractBearerToken: typeof extractBearerToken;
  isOwnerCaller: typeof isOwnerCaller;
  verifyFirebaseToken: typeof verifyFirebaseToken;
  getDoc: typeof getDoc;
  getTelegramFileStream: typeof getTelegramFileStream;
}

const defaultDeps: TelegramFileDeps = {
  extractBearerToken,
  isOwnerCaller,
  verifyFirebaseToken,
  getDoc,
  getTelegramFileStream,
};

export async function handler(
  req: Request,
  deps: TelegramFileDeps = defaultDeps,
): Promise<Response> {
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

    const url = new URL(req.url);
    const fileId = url.searchParams.get('fileId');
    if (!isNonEmptyString(fileId)) {
      return new Response(
        JSON.stringify({ error: 'Missing fileId query param' }),
        { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
      );
    }

    // Ownership is decided by an EXPLICIT `purpose`, never by the presence or
    // absence of `chatId`.
    //
    //   chat    - requires a valid Firebase bearer token AND read access to the
    //             requested chat.
    //   project - public project imagery. Guests may read it because published
    //             project docs are public; the requested fileId must belong to
    //             that published project's public image fields so this endpoint
    //             cannot be used as a generic tunnel for chat/paid archive files.
    //   archive - ALWAYS refused. Paid ZIPs are served only by
    //             `project-download` after purchase verification.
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

    if (purpose === 'project') {
      const token = deps.extractBearerToken(req);
      if (token) {
        // Signed-in users keep the previous behaviour. Token is still
        // verified so an invalid/stale bearer does not gain access.
        await deps.verifyFirebaseToken(token);
      } else {
        // Guests may read only public project imagery. Require projectId and
        // confirm the fileId is referenced by that published project's public
        // image fields, so this cannot fetch chat or paid archive files.
        const projectId = url.searchParams.get('projectId');
        if (
          !isNonEmptyString(projectId) ||
          projectId.includes('/') ||
          projectId.length > 512
        ) {
          return new Response(
            JSON.stringify({ error: 'Missing or invalid projectId' }),
            { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
          );
        }

        const allowed = await isPublicProjectImageFile(projectId, fileId, deps.getDoc);
        if (!allowed) {
          return new Response(
            JSON.stringify({ error: 'Forbidden: project image not found' }),
            { status: 403, headers: { ...headers, 'Content-Type': 'application/json' } },
          );
        }
      }
    } else {
      const token = deps.extractBearerToken(req);
      // Chat media requires a valid signed-in token (including anonymous).
      if (!token) {
        return new Response(
          JSON.stringify({ error: 'Missing Authorization header' }),
          { status: 401, headers: { ...headers, 'Content-Type': 'application/json' } },
        );
      }

      const caller = await deps.verifyFirebaseToken(token);
      const isOwner = deps.isOwnerCaller(caller);

      const chatId = url.searchParams.get('chatId');
      if (!isNonEmptyString(chatId)) {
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

    const { stream, mime, fileName, size } = await deps.getTelegramFileStream(fileId);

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
}

if (import.meta.main) {
  Deno.serve((req: Request) => handler(req));
}