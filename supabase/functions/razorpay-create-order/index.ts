/**
 * Create a Razorpay TEST order for a project.
 *
 * Contract:
 *   POST /functions/v1/razorpay-create-order
 *   Authorization: Bearer <Firebase ID token>
 *   Body: { "projectId": "<id>" }        <-- and NOTHING else
 *
 * The request body deliberately carries no amount, no currency and no seller.
 * The price is read from `projects/{projectId}` — with the CALLER's own token,
 * so the Firestore security rules decide whether they may even see it — and
 * converted to paise here. A client that sends `amount: 1` is ignored, because
 * there is nowhere for a client-supplied amount to be read from.
 *
 * Idempotency, against a double-tapped "Pay to Claim":
 *   * An already-verified purchase returns immediately with `alreadyOwned`, so
 *     re-downloading never charges again.
 *   * A recent pending order is returned again rather than a second Razorpay
 *     order being created, so an impatient double-tap cannot produce two live
 *     charges for one project.
 */

import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import {
  extractBearerToken,
  isOwnerCaller,
  verifyFirebaseToken,
} from '../_shared/firebase-auth.ts';
import {
  commit,
  decodeValue,
  getDoc,
  purchaseDocId,
} from '../_shared/firestore-admin.ts';
import {
  createOrder,
  fetchOrder,
  publicKeyId,
  rupeesToPaise,
  AmountError,
  ConfigurationError,
} from '../_shared/razorpay.ts';
import type { PurchaseRecord } from '../_shared/purchases.ts';

/** How long an unpaid order stays reusable before a new one is minted. */
const ORDER_REUSE_WINDOW_MS = 15 * 60 * 1000;

/** Firestore allows a document to be large; a project title is not. */
const MAX_TITLE = 300;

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
    if (isOwnerCaller(caller)) {
      // The seller cannot buy their own project; the card would be dead UI.
      return json({ error: 'You cannot purchase your own project' }, 403, headers);
    }

    const raw = await req.json().catch(() => null);
    const projectId = typeof raw?.projectId === 'string' ? raw.projectId.trim() : '';

    if (!projectId) {
      return json({ error: 'Missing projectId' }, 400, headers);
    }
    // Firestore document ids cannot contain '/'. Rejecting it here keeps the
    // path well-formed and prevents any traversal into another collection.
    if (projectId.includes('/') || projectId.length > 512) {
      return json({ error: 'Invalid projectId' }, 400, headers);
    }

    // Read the project with the CALLER's token so the Firestore rules gate it.
    // A student can only read a project that is `published`, which means an
    // unpublished draft cannot be ordered even by someone who knows its id.
    const projectResp = await fetch(
      `https://firestore.googleapis.com/v1/projects/student-project-app-4827` +
        `/databases/(default)/documents/projects/${encodeURIComponent(projectId)}`,
      { headers: { Authorization: `Bearer ${token}` } },
    );

    if (projectResp.status === 403 || projectResp.status === 404) {
      return json({ error: 'This project is not available' }, 404, headers);
    }
    if (!projectResp.ok) {
      return json({ error: 'Could not read this project' }, 500, headers);
    }

    const projectBody = await projectResp.json();
    const fields = projectBody?.fields ?? {};

    // Decode with the shared, map-aware decoder. A hand-rolled copy here
    // previously had no `mapValue` branch, so `fields.archive` (a Firestore
    // MAP) decoded to `null`, `archiveFileId` came back empty for EVERY
    // project, and Pay to Claim always failed with 409 "not ready for
    // download". Reusing the shared decoder keeps this in step with getDoc().
    const title = String(decodeValue(fields.title) ?? '').slice(0, MAX_TITLE);
    const price = decodeValue(fields.price);
    const available = decodeValue(fields.available) === true;
    const published = decodeValue(fields.published) === true;
    const sellerUid = String(decodeValue(fields.createdBy) ?? '');
    const archive = fields.archive ? decodeValue(fields.archive) : null;

    if (!published) {
      return json({ error: 'This project is not available' }, 404, headers);
    }
    if (!available) {
      return json({ error: 'This project is currently unavailable' }, 409, headers);
    }
    if (!sellerUid || sellerUid === caller.uid) {
      return json({ error: 'This project cannot be purchased' }, 403, headers);
    }

    // A project with no ZIP has nothing to hand over after payment. Refusing
    // here is far better than taking the money and failing at download time.
    // `archive` is already decoded by decodeValue, so read its `fileId`
    // directly rather than decoding a second time.
    const archiveFileId =
      archive && typeof archive === 'object'
        ? (archive as Record<string, unknown>).fileId
        : null;
    if (typeof archiveFileId !== 'string' || !archiveFileId) {
      return json(
        { error: 'This project is not ready for download yet' },
        409,
        headers,
      );
    }

    let amountPaise: number;
    try {
      amountPaise = rupeesToPaise(price);
    } catch (err) {
      const reason = err instanceof AmountError
        ? 'This project has no valid price'
        : 'This project cannot be purchased';
      return json({ error: reason }, 409, headers);
    }

    const purchaseId = purchaseDocId(caller.uid, projectId);

    // Re-download is free: a verified purchase short-circuits before any
    // Razorpay call is made.
    const existingSnap = await getDoc(`purchases/${purchaseId}`);
    if (existingSnap.exists) {
      const existing = existingSnap.data as unknown as PurchaseRecord;
      if (existing.status === 'verified') {
        return json(
          {
            alreadyOwned: true,
            status: 'verified',
            projectId,
            projectTitle: existing.projectTitle || title,
            amountPaise: existing.amountPaise,
            currency: existing.currency,
          },
          200,
          headers,
        );
      }
    }

    // Reuse a recent unpaid order rather than minting a second one, so a
    // double-tap cannot leave the student with two live charges for one project.
    if (existingSnap.exists) {
      const existing = existingSnap.data as unknown as PurchaseRecord;
      const createdAt = existingSnap.data.createdAt;
      const age = createdAt instanceof Date ? Date.now() - createdAt.getTime() : Infinity;

      // Only reuse a pending order if it still exists in Razorpay (test/live
      // key changes can invalidate old order ids). Otherwise fall through and
      // mint a fresh order.
      let orderStillValid = false;
      if (
        existing.status === 'pending' &&
        typeof existing.razorpayOrderId === 'string' &&
        existing.razorpayOrderId &&
        age < ORDER_REUSE_WINDOW_MS
      ) {
        try {
          await fetchOrder(existing.razorpayOrderId);
          orderStillValid = true;
        } catch {
          orderStillValid = false;
        }
      }

      if (orderStillValid) {
        return json(
          {
            reused: true,
            orderId: existing.razorpayOrderId,
            amountPaise: existing.amountPaise,
            currency: existing.currency,
            projectId,
            projectTitle: existing.projectTitle || title,
            keyId: publicKeyId(),
            prefillName: caller.email ?? '',
            prefillEmail: caller.email ?? '',
          },
          200,
          headers,
        );
      }
    }

    const now = new Date();
    // The receipt must be unique per attempt; Razorpay rejects duplicates. It
    // embeds the student and project so it is traceable in the Razorpay
    // dashboard without storing anything sensitive.
    const receipt = `ord_${Date.now()}_${caller.uid.slice(-8)}_${projectId.slice(-8)}`;

    const order = await createOrder(amountPaise, receipt, {
      studentUid: caller.uid,
      projectId,
    });

    const orderFields = {
      studentUid: caller.uid,
      projectId,
      sellerUid,
      chatId: caller.uid, // chatId IS the student's uid in this app
      amountPaise,
      currency: 'INR',
      status: 'created',
      razorpayPaymentId: null,
      receipt,
      projectTitle: title,
      createdAt: now,
      updatedAt: now,
    };

    const purchaseFields = {
      studentUid: caller.uid,
      projectId,
      sellerUid,
      chatId: caller.uid,
      status: 'pending',
      amountPaise,
      currency: 'INR',
      razorpayOrderId: order.id,
      razorpayPaymentId: null,
      projectTitle: title,
      archiveFileId,
      archiveName: 'index.zip',
      archiveSize: null,
      failureReason: null,
      createdAt: now,
      updatedAt: now,
    };

    try {
      // Both documents in one atomic commit: an order without a purchase record
      // (or the reverse) would leave the app unable to represent the state.
      await commit([
        { path: `orders/${order.id}`, fields: orderFields, createIfMissing: true },
        {
          path: `purchases/${purchaseId}`,
          fields: purchaseFields,
          // Replaces any stale pending record (e.g. an order created under a
          // different key). mergeWithoutPrecondition allows create-or-update.
          mergeWithoutPrecondition: true,
        },
      ]);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      // Idempotency / race safety: if the purchase doc already existed (concurrent
      // tap or leftover pending record), do not surface a generic 500. Re-read
      // and resume/reuse instead.
      if (msg.includes('ALREADY_EXISTS') || msg.includes('409')) {
        const snap = await getDoc(`purchases/${purchaseId}`);
        if (snap.exists) {
          const ex = snap.data as unknown as PurchaseRecord;
          if (ex.status === 'verified') {
            return json(
              {
                alreadyOwned: true,
                status: 'verified',
                projectId,
                projectTitle: ex.projectTitle || title,
                amountPaise: ex.amountPaise,
                currency: ex.currency,
              },
              200,
              headers,
            );
          }
          if (
            ex.status === 'pending' &&
            typeof ex.razorpayOrderId === 'string' &&
            ex.razorpayOrderId
          ) {
            return json(
              {
                reused: true,
                orderId: ex.razorpayOrderId,
                amountPaise: ex.amountPaise,
                currency: ex.currency,
                projectId,
                projectTitle: ex.projectTitle || title,
                keyId: publicKeyId(),
                prefillName: caller.email ?? '',
                prefillEmail: caller.email ?? '',
              },
              200,
              headers,
            );
          }
        }
      }
      console.error('razorpay-create-order: could not record the new order', msg);
      return json(
        { error: 'Could not start the payment. Please try again.' },
        500,
        headers,
      );
    }

    return json(
      {
        orderId: order.id,
        amountPaise,
        currency: 'INR',
        projectId,
        projectTitle: title,
        // The key id is public by design; the secret never leaves the server.
        keyId: publicKeyId(),
        prefillName: caller.email ?? '',
        prefillEmail: caller.email ?? '',
        // TEST MODE ONLY. The client must never be able to opt into live.
        testMode: true,
      },
      200,
      headers,
    );
  } catch (err) {
    if (err instanceof ConfigurationError) {
      console.error('razorpay-create-order not configured');
      return json({ error: 'Payments are not available right now' }, 503, headers);
    }
    const message = err instanceof Error ? err.message : '';
    if (message.includes('Missing Authorization') || message.includes('Invalid') ||
        message.includes('expired') || message.includes('not verified')) {
      return json({ error: 'Not authorised' }, 401, headers);
    }
    console.error('razorpay-create-order failed', message);
    return json({ error: 'Could not start the payment' }, 500, headers);
  }
});
