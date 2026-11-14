import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import {
  extractBearerToken,
  isOwnerCaller,
  verifyFirebaseToken,
  Caller,
} from '../_shared/firebase-auth.ts';
import {
  sendToTelegram,
  TelegramFileResult,
  normaliseMime,
  extensionOf,
  TelegramMediaType,
} from '../_shared/telegram.ts';

const MAX_FILE_SIZE = 20 * 1024 * 1024; // 20 MB

/**
 * Ceiling for the paid deliverable (the project ZIP).
 *
 * 50 MB is not an arbitrary product decision: it is the Bot API's hard
 * `sendDocument` limit, so anything larger could never be stored. Rejecting it
 * up front produces a clear 400 instead of an opaque upstream failure.
 */
const MAX_ARCHIVE_SIZE = 50 * 1024 * 1024; // 50 MB

/**
 * Multipart envelope overhead (boundaries, part headers) on top of the file.
 * Added to the limit so the pre-check below can never reject a file that the
 * in-memory size check would have accepted.
 */
const MULTIPART_OVERHEAD_BYTES = 64 * 1024;

/** The only mimes a project image upload may use, exactly as before. */
const PROJECT_MIMES = ['image/jpeg', 'image/png', 'image/webp', 'video/mp4'];

/**
 * Chat media allow-list, keyed by extension. `.webm` appears under both video
 * and audio on purpose: the uploaded MIME decides which one it is, so a Chrome
 * voice note (audio/webm) is never mistaken for a video.
 */
const CHAT_ALLOWED: Record<string, { type: TelegramMediaType; mimes: string[] }> = {
  // images
  jpg: { type: 'image', mimes: ['image/jpeg'] },
  jpeg: { type: 'image', mimes: ['image/jpeg'] },
  png: { type: 'image', mimes: ['image/png'] },
  webp: { type: 'image', mimes: ['image/webp'] },
  // video
  mp4: { type: 'video', mimes: ['video/mp4'] },
  mov: { type: 'video', mimes: ['video/quicktime'] },
  // audio
  m4a: { type: 'audio', mimes: ['audio/mp4'] },
  aac: { type: 'audio', mimes: ['audio/aac'] },
  mp3: { type: 'audio', mimes: ['audio/mpeg'] },
  ogg: { type: 'audio', mimes: ['audio/ogg'] },
  wav: { type: 'audio', mimes: ['audio/wav'] },
  // documents
  zip: { type: 'document', mimes: ['application/zip'] },
  rar: { type: 'document', mimes: ['application/vnd.rar'] },
  '7z': { type: 'document', mimes: ['application/x-7z-compressed'] },
  pdf: { type: 'document', mimes: ['application/pdf'] },
  doc: { type: 'document', mimes: ['application/msword'] },
  docx: {
    type: 'document',
    mimes: ['application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
  },
  ppt: { type: 'document', mimes: ['application/vnd.ms-powerpoint'] },
  pptx: {
    type: 'document',
    mimes: ['application/vnd.openxmlformats-officedocument.presentationml.presentation'],
  },
  xls: { type: 'document', mimes: ['application/vnd.ms-excel'] },
  xlsx: {
    type: 'document',
    mimes: ['application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  },
  txt: { type: 'document', mimes: ['text/plain'] },
};

/**
 * Browsers report no useful mime for some archive types (and
 * `application/octet-stream` for others), so those are accepted for ANY
 * allowed extension. A *wrong* specific mime is still rejected.
 */
const WILDCARD_MIMES = ['', 'application/octet-stream', 'binary/octet-stream', 'application/unknown'];

const MAX_UPLOADS_PER_WINDOW = 60;
const RATE_WINDOW_MS = 60_000;

/**
 * Best-effort per-uid upload rate limit. In-memory on purpose: it lives and
 * dies with the isolate, so a cold start resets it. It exists to stop casual
 * abuse, not to be a security boundary.
 */
const uploadLog = new Map<string, number[]>();

function rateLimited(uid: string): boolean {
  const now = Date.now();
  const cutoff = now - RATE_WINDOW_MS;
  const hits = (uploadLog.get(uid) ?? []).filter((t) => t > cutoff);

  if (hits.length >= MAX_UPLOADS_PER_WINDOW) {
    uploadLog.set(uid, hits);
    return true;
  }
  hits.push(now);
  uploadLog.set(uid, hits);

  // Opportunistic cleanup so the map cannot grow without bound.
  if (uploadLog.size > 5000) {
    for (const [key, times] of uploadLog) {
      if (!times.some((t) => t > cutoff)) uploadLog.delete(key);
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

/**
 * An error whose message is safe to return to the caller verbatim.
 *
 * Anything thrown as a plain `Error` is treated as internal and replaced with a
 * generic message, because `err.message` can embed a whole Telegram Bot API
 * response body or the name of an unconfigured secret.
 */
class ClientError extends Error {
  readonly status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
    this.name = 'ClientError';
  }
}

/**
 * Validates a chat upload against the allow-list and returns the media type to
 * store, or throws with a client-safe message.
 */
function classifyChatUpload(file: File): TelegramMediaType {
  const ext = extensionOf(file.name);
  const mime = normaliseMime(file.type);

  // `.webm` is deliberately absent from the table above: the same extension is
  // used for a Chrome voice note (audio/webm) and for a video (video/webm), so
  // the MIME decides. Everything else is decided by the extension alone.
  if (ext === 'webm') {
    if (mime === 'video/webm') return 'video';
    if (mime === 'audio/webm') return 'audio';
    throw new ClientError(400, `File type not allowed: ${file.type || 'webm'}`);
  }

  const entry = CHAT_ALLOWED[ext];
  if (!entry) {
    throw new ClientError(400, `File type not allowed: .${ext || '(none)'}`);
  }

  if (!entry.mimes.includes(mime) && !WILDCARD_MIMES.includes(mime)) {
    throw new ClientError(400, `File type not allowed: ${file.type}`);
  }

  return entry.type;
}

/**
 * Extensions a project image/video may use, and the mime each one means.
 * The extension is the fallback authority for the same reason as the chat
 * branch: a browser wrapping raw bytes in a multipart part reports
 * `application/octet-stream` for everything.
 */
const PROJECT_ALLOWED: Record<string, string> = {
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
  mp4: 'video/mp4',
};

/**
 * Validates a project upload, or throws with a client-safe message.
 *
 * The previous check compared the mime ALONE against `PROJECT_MIMES`, which
 * meant every project image uploaded from a browser failed with
 * "File type not allowed: application/octet-stream": Chrome wraps the bytes
 * the app compressed and never sets a part Content-Type, so the part always
 * arrives as octet-stream. The extension is consulted as well now, and an
 * unusable mime is only tolerated when the extension is one we already allow.
 * A *wrong specific* mime is still rejected, so this is not a hole.
 */
function classifyProjectUpload(file: File): void {
  const ext = extensionOf(file.name);
  const mime = normaliseMime(file.type);

  if (PROJECT_MIMES.includes(mime)) return;

  if (PROJECT_ALLOWED[ext] && WILDCARD_MIMES.includes(mime)) return;

  throw new ClientError(
    400,
    `File type not allowed: ${file.type || 'no type'} (.${ext || 'no extension'})`,
  );
}

/**
 * The paid deliverable: a single ZIP archive per project.
 *
 * Only `application/zip` is accepted, and only for a real `.zip` extension. The
 * extension check is not redundant belt-and-braces here — the archive is the one
 * upload whose bytes a student pays for, so an attacker must not be able to
 * relabel an arbitrary binary as a deliverable. An empty/unusable mime is
 * tolerated for the same browser-octet-stream reason as the project branch.
 */
function classifyArchiveUpload(file: File): void {
  const ext = extensionOf(file.name);
  const mime = normaliseMime(file.type);

  if (ext !== 'zip') {
    throw new ClientError(400, `Only .zip archives are accepted (.${ext || 'no extension'})`);
  }
  if (mime !== 'application/zip' && !WILDCARD_MIMES.includes(mime)) {
    throw new ClientError(400, `File type not allowed: ${file.type}`);
  }
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get('origin');
  const corsResponse = handleCors(req);
  if (corsResponse) return corsResponse;

  const headers = corsHeaders(origin);

  // Server-side enforcement of the CORS allow-list; see telegram-file.
  if (!isOriginAllowed(origin)) {
    return json({ error: 'Origin not allowed' }, 403, headers);
  }

  try {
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

    const token = extractBearerToken(req);
    if (!token) throw new Error('Missing Authorization header');

    const caller: Caller = await verifyFirebaseToken(token);
    const isOwner = isOwnerCaller(caller);

    const contentType = req.headers.get('content-type') ?? '';
    if (!contentType.includes('multipart/form-data')) {
      return json({ error: 'Expected multipart/form-data' }, 400, headers);
    }

    // REJECT AN OVERSIZED BODY BEFORE `formData()`.
    //
    // `req.formData()` buffers the entire multipart payload into memory. The
    // per-file limit below therefore ran only AFTER the whole body had already
    // been materialised, so the 20 MB cap bounded nothing: a caller could send
    // a multi-hundred-megabyte body and exhaust the isolate. Comparing the
    // advertised Content-Length first makes the limit meaningful.
    //
    // A missing Content-Length (chunked encoding) cannot be pre-checked, so the
    // in-memory `file.size` checks below remain the backstop for that case.
    const declaredLength = Number(req.headers.get('content-length'));
    if (Number.isFinite(declaredLength) && declaredLength > MAX_ARCHIVE_SIZE + MULTIPART_OVERHEAD_BYTES) {
      return json({ error: 'File exceeds the 50 MB limit' }, 400, headers);
    }

    const formData = await req.formData();

    // `String()` on an untrusted multipart value would stringify a File part to
    // "[object File]". Only a real string part is honoured.
    const rawPurpose = formData.get('purpose');
    const purpose = typeof rawPurpose === 'string' ? rawPurpose : 'project';
    const rawChatId = formData.get('chatId');
    const chatId = typeof rawChatId === 'string' ? rawChatId : '';

    let result: TelegramFileResult;

    if (purpose === 'chat') {
      if (!chatId) {
        return json({ error: 'Missing chatId for chat uploads' }, 400, headers);
      }
      // A student may only ever upload into their own chat. The owner may
      // upload into any chat, but still only as themselves.
      if (!isOwner && chatId !== caller.uid) {
        return json({ error: 'Forbidden: not your chat' }, 403, headers);
      }
      if (rateLimited(caller.uid)) {
        return json(
          { error: 'Too many uploads, please wait a minute and try again' },
          429,
          headers,
        );
      }

      const file = formData.get('file');
      if (!(file instanceof File)) {
        return json({ error: 'Missing file field' }, 400, headers);
      }
      if (file.size > MAX_FILE_SIZE) {
        return json({ error: 'File exceeds 20 MB limit' }, 400, headers);
      }
      if (file.size === 0) {
        return json({ error: 'File is empty' }, 400, headers);
      }

      // Throws with a client-safe message when the extension/mime is not allowed.
      classifyChatUpload(file);

      result = await sendToTelegram(file, file.name);
    } else if (purpose === 'project') {
      if (!isOwner) {
        return json({ error: 'Forbidden: not an owner' }, 403, headers);
      }
      // The owner branches were previously unthrottled, which let the account
      // loop 20 MB uploads at full speed and burn the channel's quota.
      if (rateLimited(caller.uid)) {
        return json(
          { error: 'Too many uploads, please wait a minute and try again' },
          429,
          headers,
        );
      }

      const file = formData.get('file');
      if (!(file instanceof File)) {
        return json({ error: 'Missing file field' }, 400, headers);
      }
      if (file.size > MAX_FILE_SIZE) {
        return json({ error: 'File exceeds 20 MB limit' }, 400, headers);
      }
      if (file.size === 0) {
        return json({ error: 'File is empty' }, 400, headers);
      }

      // Extension-aware; throws with a client-safe message when not allowed.
      classifyProjectUpload(file);

      result = await sendToTelegram(file, file.name);
    } else if (purpose === 'archive') {
      // The seller's paid deliverable. Owner-only, exactly like project media.
      if (!isOwner) {
        return json({ error: 'Forbidden: not an owner' }, 403, headers);
      }
      if (rateLimited(caller.uid)) {
        return json(
          { error: 'Too many uploads, please wait a minute and try again' },
          429,
          headers,
        );
      }

      const file = formData.get('file');
      if (!(file instanceof File)) {
        return json({ error: 'Missing file field' }, 400, headers);
      }
      if (file.size === 0) {
        return json({ error: 'File is empty' }, 400, headers);
      }
      if (file.size > MAX_ARCHIVE_SIZE) {
        return json({ error: 'File exceeds the 50 MB limit' }, 400, headers);
      }

      classifyArchiveUpload(file);

      result = await sendToTelegram(file, file.name);
    } else {
      return json({ error: 'Unknown purpose' }, 400, headers);
    }

    return json(result, 200, headers);
  } catch (err) {
    // A ClientError carries a message written by this file that describes only
    // the caller's own file, so it is safe to return verbatim.
    if (err instanceof ClientError) return json({ error: err.message }, err.status, headers);

    const message = err instanceof Error ? err.message : 'Internal error';

    const auth = message.includes('Missing Authorization') ||
      message.includes('Invalid') ||
      message.includes('expired') ||
      message.includes('not verified') ||
      message.includes('missing a user id');

    // Everything else is internal: log the real cause for the operator and
    // return something that cannot disclose service topology or secret names.
    // The raw text can embed a whole Telegram Bot API error body or the name of
    // an unconfigured secret ("TELEGRAM_BOT_TOKEN not set").
    console.error('telegram-upload failed', message);

    return json(
      { error: auth ? 'Not authorised.' : 'Upload failed. Please try again.' },
      auth ? 401 : message.includes('Telegram') ? 502 : 500,
      headers,
    );
  }
});