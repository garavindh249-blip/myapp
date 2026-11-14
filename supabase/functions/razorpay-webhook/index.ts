/**
 * Razorpay webhook — the reconciliation and recovery path.
 *
 * Contract:
 *   POST /functions/v1/razorpay-webhook
 *   Header: X-Razorpay-Signature: <hex HMAC of the RAW body>
 *
 * This endpoint exists because the client-driven path is not trustworthy on its
 * own. If the student's app is killed, loses signal, or crashes between the
 * checkout completing and `razorpay-verify-payment` running, nothing would ever
 * unlock the purchase — the money moved but the backend never heard about it.
 * Razorpay retries webhooks, so this closes that gap.
 *
 * Authentication is the SIGNATURE, not a Firebase token: the caller is Razorpay,
 * not the app. The signature is computed over the raw request body with the
 * shared webhook secret, which is a DIFFERENT secret from the API key secret
 * and must be configured separately. An absent secret fails closed.
 *
 * `event` and `payload` are accepted but never trusted for the decision: the
 * payment is re-fetched from Razorpay's API and reconciled against the stored
 * order, exactly as the client path does. A replayed or forged webhook
 * therefore cannot unlock anything.
 */

import { corsHeaders } from '../_shared/cors.ts';
import { verifyWebhookSignature, isCaptured, fetchPayment } from '../_shared/razorpay.ts';
import { fulfilPurchase } from '../_shared/purchases.ts';

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return new Response(
      JSON.stringify({ error: 'Method not allowed' }),
      {
        status: 405,
        headers: { Allow: 'POST', 'Content-Type': 'application/json' },
      },
    );
  }

  // Razorpay sends no Origin; CORS is irrelevant here and the headers exist only
  // so the function is reachable through the same gateway as the others.
  void corsHeaders(null);

  let rawBody: string;
  try {
    rawBody = await req.text();
  } catch {
    return json({ error: 'Could not read request body' }, 400);
  }

  const signature = req.headers.get('x-razorpay-signature');

  let signatureValid: boolean;
  try {
    signatureValid = await verifyWebhookSignature(rawBody, signature);
  } catch {
    signatureValid = false;
  }

  if (!signatureValid) {
    // No detail about which check failed, and no fallback path.
    console.error('razorpay-webhook rejected: bad or missing signature');
    return json({ error: 'Invalid signature' }, 401);
  }

  let event: string;
  let payload: any;
  try {
    const parsed = JSON.parse(rawBody);
    event = typeof parsed?.event === 'string' ? parsed.event : '';
    payload = parsed?.payload;
  } catch {
    // A correctly signed but unparseable body is a Razorpay-side problem.
    return json({ error: 'Invalid payload' }, 400);
  }

  // Only the two events that can mean money is actually available. `authorized`
  // is NOT included on purpose: an authorization is a hold, not a capture, and
  // fulfilling on it would unlock a project that may never be paid for.
  if (event !== 'payment.captured' && event !== 'order.paid') {
    return json({ ok: true, ignored: event || 'unknown' }, 200);
  }

  const paymentEntity = payload?.payment?.entity;
  const orderEntity = payload?.order?.entity;

  const orderId: string | undefined =
    paymentEntity?.order_id ?? orderEntity?.id;
  const paymentId: string | undefined = paymentEntity?.id;

  if (!orderId || !paymentId) {
    return json({ ok: true, ignored: 'no order or payment id' }, 200);
  }

  // Reconcile against Razorpay's own API rather than trusting the webhook body.
  // This is what makes a replayed webhook harmless.
  try {
    const payment = await fetchPayment(paymentId);
    if (!isCaptured(payment)) {
      return json({ ok: true, ignored: 'payment not captured' }, 200);
    }
  } catch (err) {
    // Transient upstream failure. Returning non-2xx makes Razorpay retry, which
    // is exactly the right behaviour — better than dropping the event.
    console.error('razorpay-webhook: could not reconcile payment', err instanceof Error ? err.message : '');
    return json({ error: 'Could not reconcile' }, 502);
  }

  try {
    const result = await fulfilPurchase(orderId, paymentId);

    switch (result.outcome) {
      case 'verified':
        console.log(`razorpay-webhook fulfilled order ${orderId}`);
        return json({ ok: true, outcome: result.outcome }, 200);

      case 'already':
        // A duplicate delivery. Acknowledge so Razorpay stops retrying.
        return json({ ok: true, outcome: result.outcome }, 200);

      case 'mismatch':
        console.error(
          `razorpay-webhook mismatch for order ${orderId}: ${result.reason}`,
        );
        // Acknowledge: retrying cannot fix a genuine mismatch, and a 4xx would
        // make Razorpay retry forever. The operator is alerted by the log.
        return json({ ok: false, outcome: result.outcome }, 200);

      case 'not_paid':
        return json({ ok: false, outcome: result.outcome }, 202);

      case 'not_found':
        // An order id this backend does not know. Nothing to fulfil.
        return json({ ok: false, outcome: result.outcome }, 200);

      default:
        return json({ ok: false, outcome: 'conflict' }, 200);
    }
  } catch (err) {
    console.error('razorpay-webhook failed', err instanceof Error ? err.message : '');
    return json({ error: 'Could not fulfil' }, 500);
  }
});
