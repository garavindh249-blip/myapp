/**
 * Read the caller's own purchase state for a project.
 *
 * Contract:
 *   GET /functions/v1/purchase-status?projectId=<id>
 *   Authorization: Bearer <Firebase ID token>
 *
 * This is how the app answers "may I show Download, or Pay to Claim?" after a
 * payment, and how it recovers if the app was killed mid-checkout. It reads only
 * the caller's own purchase document, so a student can never observe another
 * student's state by changing a parameter.
 *
 * `verified` is reported from the STORED server-side status. The client cannot
 * influence it, which is the point: the UI's unlocked state is a rendering of
 * server truth, not a local flag.
 */

import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import { extractBearerToken, verifyFirebaseToken } from '../_shared/firebase-auth.ts';
import { getDoc, purchaseDocId } from '../_shared/firestore-admin.ts';
import type { PurchaseRecord } from '../_shared/purchases.ts';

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

    const snap = await getDoc(`purchases/${purchaseDocId(caller.uid, projectId)}`);

    if (!snap.exists) {
      return json({ status: 'none', verified: false, projectId }, 200, headers);
    }

    const purchase = snap.data as unknown as PurchaseRecord;

    return json(
      {
        status: purchase.status,
        verified: purchase.status === 'verified',
        projectId: purchase.projectId,
        projectTitle: purchase.projectTitle,
        amountPaise: purchase.amountPaise,
        currency: purchase.currency,
        hasArchive: typeof purchase.archiveFileId === 'string' && !!purchase.archiveFileId,
        failureReason: purchase.failureReason ?? null,
      },
      200,
      headers,
    );
  } catch (err) {
    const message = err instanceof Error ? err.message : '';
    if (message.includes('Missing Authorization') || message.includes('Invalid') ||
        message.includes('expired') || message.includes('not verified')) {
      return json({ error: 'Not authorised' }, 401, headers);
    }
    console.error('purchase-status failed', message);
    return json({ error: 'Could not read the purchase status' }, 500, headers);
  }
});
