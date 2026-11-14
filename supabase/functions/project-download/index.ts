/**
 * Authorised download of a purchased project archive.
 *
 * Contract:
 *   GET /functions/v1/project-download?projectId=<id>
 *   Authorization: Bearer <Firebase ID token>
 *
 * THE ENFORCEMENT BOUNDARY
 *
 *   This function is the boundary, and it is enforced server-side. It checks,
 *   in order, that the caller holds a valid Firebase ID token AND that
 *   `purchases/{callerUid}__{projectId}` has `status == 'verified'`.
 *   Authentication ALONE is not sufficient — being signed in as a real student
 *   grants nothing here.
 *
 *   The Telegram `file_id` is resolved on the server and never returned, and
 *   the bot token never leaves the server. The client receives raw ZIP bytes
 *   and nothing else: no permanent URL, no reusable link, no file handle that
 *   could be replayed by someone else.
 *
 *   `telegram-file` separately refuses `purpose=archive` outright, so the
 *   archive cannot be reached through the chat-media path even by a signed-in
 *   user who somehow learns its `file_id`.
 */

import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import { extractBearerToken, verifyFirebaseToken } from '../_shared/firebase-auth.ts';
import { getDoc, purchaseDocId } from '../_shared/firestore-admin.ts';
import { getTelegramFileStream } from '../_shared/telegram.ts';
import type { PurchaseRecord } from '../_shared/purchases.ts';

/** Telegram's own download ceiling, enforced before anything is streamed. */
const MAX_ARCHIVE_BYTES = 50 * 1024 * 1024;

/** Always `index.zip`, per the app's download contract. */
const DOWNLOAD_FILE_NAME = 'index.zip';

function json(body: unknown, status: number, headers: Headers): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...Object.fromEntries(headers), 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get('origin');
  const corsResponse = handleCors(req);
  if (corsResponse) return corsResponse;

  const headers = corsHeaders(origin);
  if (!isOriginAllowed(origin)) {
    return json({ error: 'Origin not allowed' }, 403, headers);
  }

  if (req.method !== 'GET') {
    return new Response(
      JSON.stringify({ error: 'Method not allowed' }),
      {
        status: 405,
        headers: {
          ...Object.fromEntries(headers),
          Allow: 'GET',
          'Content-Type': 'application/json',
        },
      },
    );
  }

  try {
    const token = extractBearerToken(req);
    if (!token) return json({ error: 'Missing Authorization header' }, 401, headers);

    const caller = await verifyFirebaseToken(token);

    const projectId = new URL(req.url).searchParams.get('projectId') ?? '';
    if (!projectId || projectId.includes('/') || projectId.length > 512) {
      return json({ error: 'Missing or invalid projectId' }, 400, headers);
    }

    // A purchase is keyed by the STUDENT who paid, so this can only ever return
    // the caller's own record. There is no parameter that could select another
    // student's purchase.
    const purchaseId = purchaseDocId(caller.uid, projectId);
    const snap = await getDoc(`purchases/${purchaseId}`);

    if (!snap.exists) {
      return json({ error: 'No purchase found for this project' }, 403, headers);
    }

    const purchase = snap.data as unknown as PurchaseRecord;

    if (purchase.status !== 'verified') {
      // A pending or failed purchase is explicitly NOT unlocked. This is the
      // check that a forged local "purchased" flag cannot get past.
      return json(
        { error: 'Payment for this project is not complete', status: purchase.status },
        403,
        headers,
      );
    }

    const fileId = purchase.archiveFileId;
    if (typeof fileId !== 'string' || !fileId) {
      return json({ error: 'This project has no archive attached yet' }, 409, headers);
    }

    const { stream, mime, size } = await getTelegramFileStream(fileId, DOWNLOAD_FILE_NAME);

    if (size > MAX_ARCHIVE_BYTES) {
      return json({ error: 'This archive is too large to download' }, 413, headers);
    }

    const responseHeaders = new Headers(headers);
    responseHeaders.set('Content-Type', mime || 'application/zip');
    if (size > 0) responseHeaders.set('Content-Length', String(size));
    // Must NOT be a shared/public cache: the bytes are entitlements.
    responseHeaders.set('Cache-Control', 'private, no-store, max-age=0');
    responseHeaders.set('X-Content-Type-Options', 'nosniff');
    responseHeaders.set('Content-Disposition', `attachment; filename="${DOWNLOAD_FILE_NAME}"`);

    return new Response(stream, { status: 200, headers: responseHeaders });
  } catch (err) {
    const message = err instanceof Error ? err.message : '';
    if (message.includes('Missing Authorization') || message.includes('Invalid') ||
        message.includes('expired') || message.includes('not verified')) {
      return json({ error: 'Not authorised' }, 401, headers);
    }
    // Never echo the upstream Telegram error body or the secret names.
    console.error('project-download failed', message);
    return json({ error: 'Could not download this project' }, 500, headers);
  }
});
