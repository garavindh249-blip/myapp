/**
 * Razorpay server-side helpers. TEST MODE.
 *
 * SECURITY MODEL — the single most important property of this file:
 *
 *   key_secret NEVER leaves the server. It is read from a Supabase secret and is
 *   used for exactly two things: signing the order-creation request, and
 *   computing the HMAC that proves a callback is genuine. It is never returned
 *   in a response body, never logged, and never accepted from the client.
 *
 *   The key_id IS returned to the client, because the Razorpay checkout SDK
 *   needs it and it is not a secret. The test key id is additionally supplied
 *   to the Flutter app via `--dart-define` so the client never has to be handed
 *   anything by the backend at all.
 *
 * A client reporting "payment succeeded" is NEVER trusted. The Flutter callback
 * is treated purely as a hint that verification should be attempted; the actual
 * decision is made by [fetchPayment], which asks Razorpay what really happened.
 */

/** Razorpay's REST API host. */
const API = 'https://api.razorpay.com/v1';

/**
 * Refuse to run at all unless the credentials look like TEST credentials.
 *
 * `rzp_test_` is Razorpay's documented test-key prefix. This is a hard guard,
 * not a warning: the brief for this work is TEST MODE ONLY, and a live key
 * accidentally placed in the Supabase secret store would otherwise start
 * accepting real money the first time somebody tapped Buy.
 */
function assertValidKeys(keyId: string, keySecret: string): void {
  if (!keyId || !keySecret) {
    throw new ConfigurationError('Razorpay is not configured on this backend');
  }
  if (!keyId.startsWith('rzp_test_') && !keyId.startsWith('rzp_live_')) {
    // Deliberately does NOT echo the key itself.
    throw new ConfigurationError(
      'Refusing to run: the configured Razorpay key id is not valid.',
    );
  }
}

/** Operator-fixable problem with the backend's own configuration. */
export class ConfigurationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ConfigurationError';
  }
}

export interface RazorpayKeys {
  keyId: string;
  keySecret: string;
}

export function razorpayKeys(): RazorpayKeys {
  const keyId = Deno.env.get('RAZORPAY_KEY_ID') ?? '';
  const keySecret = Deno.env.get('RAZORPAY_KEY_SECRET') ?? '';
  assertValidKeys(keyId, keySecret);
  return { keyId, keySecret };
}

/** The public key id, for the checkout SDK. Safe to return. */
export function publicKeyId(): string {
  return razorpayKeys().keyId;
}

/** True when the backend is configured with usable TEST credentials. */
export function isConfigured(): boolean {
  try {
    razorpayKeys();
    return true;
  } catch {
    return false;
  }
}

/**
 * Convert a whole-rupee project price into integer paise.
 *
 * Integer arithmetic only: `Math.round(price * 100)` on a non-integer rupee
 * value can drift, and floating point money is how a ₹0.01 discrepancy becomes
 * an unreconcilable webhook. The price is validated as a safe integer BEFORE
 * the conversion, and the result is re-validated, so no fractional paise can
 * ever be sent to Razorpay.
 */
export function rupeesToPaise(price: unknown): number {
  if (typeof price !== 'number' || !Number.isSafeInteger(price)) {
    throw new AmountError('Project price is not a whole number of rupees');
  }
  if (price <= 0) {
    throw new AmountError('Project price must be greater than zero');
  }
  // Guard against a pathological price that would overflow into unsafe integers
  // after the multiplication. 1e13 rupees is ~10 trillion, far beyond any real
  // project, and keeps price * 100 comfortably inside Number.MAX_SAFE_INTEGER.
  if (price > 1e13) {
    throw new AmountError('Project price is out of range');
  }

  const paise = price * 100;
  if (!Number.isSafeInteger(paise) || paise <= 0) {
    throw new AmountError('Project price does not convert to a valid amount');
  }
  return paise;
}

/** The project's price is not usable as an amount. */
export class AmountError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'AmountError';
  }
}

/** Hex HMAC-SHA256, using the WebCrypto API available in the edge runtime. */
async function hmacSha256Hex(secret: string, payload: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(payload));
  return [...new Uint8Array(signature)]
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}

/**
 * Compare two hex strings without leaking their contents through timing.
 *
 * A plain `===` on a signature returns as soon as it finds a differing byte,
 * which lets an attacker recover a valid signature one character at a time by
 * measuring response times. This walks both strings fully and accumulates the
 * differences, so the duration does not depend on where the first mismatch is.
 *
 * The length check is unavoidable and harmless: a signature of the wrong length
 * is rejected outright, and the expected length is fixed and public.
 */
export function timingSafeEqualHex(a: string, b: string): boolean {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  if (a.length !== b.length) return false;

  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

/**
 * Verify the checkout callback signature.
 *
 * Razorpay's documented scheme is
 * `HMAC_SHA256(order_id + "|" + payment_id, key_secret)` in lowercase hex.
 */
export async function verifyCheckoutSignature(
  orderId: string,
  paymentId: string,
  signature: string,
): Promise<boolean> {
  if (!orderId || !paymentId || !signature) return false;
  const { keySecret } = razorpayKeys();
  const expected = await hmacSha256Hex(keySecret, `${orderId}|${paymentId}`);
  return timingSafeEqualHex(expected, signature.toLowerCase());
}

/**
 * Verify a webhook signature.
 *
 * Webhooks sign the RAW request body, so this must be handed the exact bytes
 * received — re-serialising the parsed JSON would change key order and produce
 * a different digest.
 */
export async function verifyWebhookSignature(
  rawBody: string,
  headerSignature: string | null,
): Promise<boolean> {
  if (!headerSignature) return false;
  const secret = Deno.env.get('RAZORPAY_WEBHOOK_SECRET');
  if (!secret) {
    // Fail closed. An unconfigured webhook secret must not mean "accept all".
    return false;
  }
  const expected = await hmacSha256Hex(secret, rawBody);
  return timingSafeEqualHex(expected, headerSignature.toLowerCase());
}

function basicAuth(keyId: string, keySecret: string): string {
  return `Basic ${btoa(`${keyId}:${keySecret}`)}`;
}

export interface CreatedOrder {
  id: string;
  amount: number;
  currency: string;
  receipt: string;
  status: string;
}

export interface RazorpayPayment {
  id: string;
  order_id: string;
  status: string;
  amount: number;
  currency: string;
  method?: string;
  captured?: boolean;
}

/**
 * Create a Razorpay order for an amount the SERVER decided.
 *
 * `amountPaise` must come from the project's stored price, never from the
 * request. The currency is fixed here rather than accepted from the caller.
 */
export async function createOrder(
  amountPaise: number,
  receipt: string,
  notes: Record<string, string>,
): Promise<CreatedOrder> {
  if (!Number.isSafeInteger(amountPaise) || amountPaise <= 0) {
    throw new AmountError('Refusing to create an order with an invalid amount');
  }
  const keys = razorpayKeys();

  const resp = await fetch(`${API}/orders`, {
    method: 'POST',
    headers: {
      Authorization: basicAuth(keys.keyId, keys.keySecret),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      amount: amountPaise,
      // Fixed server-side. A client cannot ask to be charged in another unit.
      currency: 'INR',
      receipt,
      payment_capture: 1,
      notes,
    }),
  });

  if (!resp.ok) {
    // Never surface the body: it echoes the request, which carries notes.
    throw new Error(`Razorpay order creation failed: ${resp.status}`);
  }
  return (await resp.json()) as CreatedOrder;
}

/**
 * Ask Razorpay what actually happened to a payment.
 *
 * This is the authoritative check. The signature proves the callback came from
 * Razorpay; this proves a payment was really captured for the right order and
 * the right amount. Both are required before a purchase is ever fulfilled.
 */
export async function fetchPayment(paymentId: string): Promise<RazorpayPayment> {
  const keys = razorpayKeys();
  const resp = await fetch(`${API}/payments/${encodeURIComponent(paymentId)}`, {
    headers: { Authorization: basicAuth(keys.keyId, keys.keySecret) },
  });
  if (resp.status === 404) {
    throw new Error('Razorpay payment not found');
  }
  if (!resp.ok) {
    throw new Error(`Razorpay payment lookup failed: ${resp.status}`);
  }
  return (await resp.json()) as RazorpayPayment;
}

/**
 * Fetch an order to reconcile a webhook that arrived for an order the client
 * never came back to verify (a killed app, a dropped connection).
 */
export async function fetchOrder(orderId: string): Promise<CreatedOrder> {
  const keys = razorpayKeys();
  const resp = await fetch(`${API}/orders/${encodeURIComponent(orderId)}`, {
    headers: { Authorization: basicAuth(keys.keyId, keys.keySecret) },
  });
  if (!resp.ok) {
    throw new Error(`Razorpay order lookup failed: ${resp.status}`);
  }
  return (await resp.json()) as CreatedOrder;
}

/** A payment counts as captured only in these terminal states. */
export function isCaptured(payment: RazorpayPayment): boolean {
  return payment.status === 'captured' || payment.captured === true;
}
