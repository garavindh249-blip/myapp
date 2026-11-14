/**
 * Verify a Razorpay TEST payment and, only then, fulfil the purchase.
 *
 * Contract:
 *   POST /functions/v1/razorpay-verify-payment
 *   Authorization: Bearer <Firebase ID token>
 *   Body: { razorpayOrderId, razorpayPaymentId, razorpaySignature }
 *
 * WHAT THIS ENDPOINT IS NOT: a way for the client to say "I paid". The body
 * carries no success flag, because there is nothing a client could say that
 * would be believed. Fulfilment requires, in order:
 *
 *   1. A valid Firebase ID token, matching the student on the stored order.
 *   2. A stored order that exists and belongs to that student.
 *   3. A valid HMAC signature over `orderId|paymentId` using the server's
 *      key secret — so the callback provably came from Razorpay.
 *   4. An AUTHORITATIVE lookup of the payment at Razorpay, confirming it is
 *      captured and that its order id, amount and currency match the stored
 *      order exactly.
 *
 * Steps 3 and 4 are both required. The signature alone proves authenticity but
 * not that money moved; the lookup alone would accept a payment id the client
 * invented. Together they are the minimum that can be trusted.
 *
 * Idempotent: a duplicate or retried callback returns the same success without
 * fulfilling twice.
 */

import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import { extractBearerToken, verifyFirebaseToken } from '../_shared/firebase-auth.ts';
import { getDoc } from '../_shared/firestore-admin.ts';
import { verifyCheckoutSignature, ConfigurationError } from '../_shared/razorpay.ts';
import { fulfilPurchase, type OrderRecord } from '../_shared/purchases.ts';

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

    const raw = await req.json().catch(() => null);
    const orderId = typeof raw?.razorpayOrderId === 'string' ? raw.razorpayOrderId.trim() : '';
    const paymentId = typeof raw?.razorpayPaymentId === 'string'
      ? raw.razorpayPaymentId.trim()
      : '';
    const signature = typeof raw?.razorpaySignature === 'string'
      ? raw.razorpaySignature.trim()
      : '';

    if (!orderId || !paymentId || !signature) {
      return json({ error: 'Missing payment details' }, 400, headers);
    }
    if (orderId.includes('/') || paymentId.includes('/') || orderId.length > 128 || paymentId.length > 128) {
      return json({ error: 'Invalid payment details' }, 400, headers);
    }

    // Ownership: the order must belong to the authenticated student. Without
    // this, any signed-in user could submit someone else's captured payment and
    // unlock a project in their own name.
    const orderSnap = await getDoc(`orders/${orderId}`);
    if (!orderSnap.exists) {
      return json({ error: 'Unknown order' }, 404, headers);
    }
    const order = orderSnap.data as unknown as OrderRecord;
    if (order.studentUid !== caller.uid) {
      // Deliberately the same shape as "unknown order": revealing that someone
      // else's order id exists would be an information leak.
      return json({ error: 'Unknown order' }, 404, headers);
    }

    // Step 3: authenticity of the callback.
    let signatureValid = false;
    try {
      signatureValid = await verifyCheckoutSignature(orderId, paymentId, signature);
    } catch (err) {
      if (err instanceof ConfigurationError) {
        console.error('razorpay-verify-payment not configured');
        return json({ error: 'Payments are not available right now' }, 503, headers);
      }
      throw err;
    }

    if (!signatureValid) {
      // Do not say which half was wrong.
      return json({ error: 'Payment verification failed' }, 400, headers);
    }

    // Steps 4 and the fulfilment itself, shared with the webhook path.
    const result = await fulfilPurchase(orderId, paymentId);

    switch (result.outcome) {
      case 'verified':
      case 'already':
        return json(
          {
            verified: true,
            alreadyVerified: result.outcome === 'already',
            projectId: result.purchase.projectId,
            projectTitle: result.purchase.projectTitle,
            amountPaise: result.purchase.amountPaise,
            currency: result.purchase.currency,
          },
          200,
          headers,
        );

      case 'mismatch':
        // The signature was genuine but the payment does not correspond to this
        // order's amount/currency/order. This is a real anomaly: record it and
        // do NOT unlock anything.
        console.error(
          `razorpay-verify-payment mismatch for order ${orderId}: ${result.reason}`,
        );
        return json({ error: 'Payment could not be verified' }, 409, headers);

      case 'not_paid':
        // Uncaptured, or Razorpay was unreachable. Either way the purchase stays
        // pending; the webhook or a retry can still complete it.
        return json({ verified: false, status: 'pending', error: result.reason }, 202, headers);

      case 'not_found':
        return json({ error: 'Unknown order' }, 404, headers);

      default:
        return json({ error: 'Payment could not be verified' }, 409, headers);
    }
  } catch (err) {
    const message = err instanceof Error ? err.message : '';
    if (message.includes('Missing Authorization') || message.includes('Invalid') ||
        message.includes('expired') || message.includes('not verified')) {
      return json({ error: 'Not authorised' }, 401, headers);
    }
    console.error('razorpay-verify-payment failed', message);
    return json({ error: 'Payment could not be verified' }, 500, headers);
  }
});
