/**
 * Backend unit tests for the payment security primitives.
 *
 * Run with:  deno test supabase/functions/_shared/razorpay_test.ts
 * (or through the wrapper at the bottom of this file's instructions)
 *
 * These cover the parts that MUST be right, because a mistake in any of them
 * either takes money or hands out a paid product for free:
 *
 *   * amount conversion  â€” integer-only, bounds, and never a fractional paise
 *   * signature verify   â€” correct HMAC accepted, tampering rejected
 *   * timing-safe compareâ€” length and content handling
 *   * TEST-MODE guard    â€” a live key is refused outright
 *
 * Every test is offline. No network call is made and no real payment exists.
 */

/**
 * Minimal assertion helpers.
 *
 * Deno's `node:assert` type definitions in this version do not expose the
 * `strict` variants as named exports, and pulling in a compat shim to get
 * `assertEquals` is not worth it for a file this size. These four cover
 * everything the tests need and fail loudly with the actual values, which is
 * what matters when a money-handling test breaks.
 */
function assert(condition: unknown, message = 'assertion failed'): asserts condition {
  if (!condition) throw new Error(message);
}

function assertEquals<T>(actual: T, expected: T, message?: string): void {
  if (!Object.is(actual, expected)) {
    throw new Error(
      message ?? `expected ${String(expected)} but got ${String(actual)}`,
    );
  }
}

function assertFalse(value: unknown, message = 'expected false'): void {
  if (value !== false) throw new Error(`${message} (got ${String(value)})`);
}

function assertThrows(fn: () => unknown, ErrorType?: new (...args: any[]) => Error): void {
  try {
    fn();
  } catch (err) {
    if (ErrorType && !(err instanceof ErrorType)) {
      throw new Error(`expected ${ErrorType.name} but got ${(err as Error)?.name}`);
    }
    return;
  }
  throw new Error('expected the call to throw, but it returned');
}

async function assertRejects(
  fn: () => Promise<unknown>,
  ErrorType?: new (...args: any[]) => Error,
): Promise<void> {
  try {
    await fn();
  } catch (err) {
    if (ErrorType && !(err instanceof ErrorType)) {
      throw new Error(`expected ${ErrorType.name} but got ${(err as Error)?.name}`);
    }
    return;
  }
  throw new Error('expected the call to reject, but it resolved');
}
import {
  AmountError,
  ConfigurationError,
  isCaptured,
  rupeesToPaise,
  timingSafeEqualHex,
  verifyCheckoutSignature,
  verifyWebhookSignature,
} from './razorpay.ts';

// A syntactically valid TEST key. It is not a real credential and grants access
// to nothing; it exists so the TEST-MODE guard has something to accept.
const TEST_KEY_ID = 'rzp_test_ExAmPlE0000000000000';
const TEST_KEY_SECRET = 'test-secret-not-a-real-credential';

/**
 * Run `fn` with temporary environment variables.
 *
 * MUST be awaited by async callbacks. A naive `try { return fn() } finally {â€¦}`
 * would restore the variables synchronously, before the returned promise ever
 * settles, so the code under test would observe the ORIGINAL environment and
 * fail with a confusing "not configured" error.
 */
async function withEnv(
  vars: Record<string, string>,
  fn: () => Promise<void>,
): Promise<void> {
  const previous = new Map<string, string | undefined>();
  for (const [key, value] of Object.entries(vars)) {
    previous.set(key, Deno.env.get(key));
    Deno.env.set(key, value);
  }
  try {
    await fn();
  } finally {
    for (const [key, value] of previous) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
  }
}

/** HMAC-SHA256 in hex, the same primitive the module uses. */
async function hmacHex(secret: string, payload: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(payload));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

Deno.test('rupeesToPaise converts whole rupees to integer paise', () => {
  assertEquals(rupeesToPaise(1), 100);
  assertEquals(rupeesToPaise(100), 10000);
  assertEquals(rupeesToPaise(2499), 249900);
  // A price of zero is deliberately NOT accepted: there is nothing to charge,
  // and accepting it would create a zero-amount order that Razorpay rejects
  // later with a far less obvious error.
  assertThrows(() => rupeesToPaise(0), AmountError);
});

Deno.test('rupeesToPaise rejects zero and negative prices', () => {
  assertThrows(() => rupeesToPaise(0), AmountError);
  assertThrows(() => rupeesToPaise(-100), AmountError);
  assertThrows(() => rupeesToPaise(-1), AmountError);
});

Deno.test('rupeesToPaise rejects a non-integer rupee value', () => {
  // A fractional rupee would produce fractional paise, which Razorpay rejects
  // and which cannot be reconciled. It must fail loudly, not round silently.
  assertThrows(() => rupeesToPaise(10.5), AmountError);
  assertThrows(() => rupeesToPaise(0.1), AmountError);
});

Deno.test('rupeesToPaise rejects non-numbers and unsafe values', () => {
  assertThrows(() => rupeesToPaise('100'), AmountError);
  assertThrows(() => rupeesToPaise(null), AmountError);
  assertThrows(() => rupeesToPaise(undefined), AmountError);
  assertThrows(() => rupeesToPaise(Number.NaN), AmountError);
  assertThrows(() => rupeesToPaise(Number.POSITIVE_INFINITY), AmountError);
  assertThrows(() => rupeesToPaise(1e14), AmountError);
  assertThrows(() => rupeesToPaise(Number.MAX_SAFE_INTEGER), AmountError);
});

Deno.test('every converted amount is a safe integer of paise', () => {
  for (const price of [1, 7, 99, 100, 12345, 999999]) {
    const paise = rupeesToPaise(price);
    assert(Number.isSafeInteger(paise), `${price} did not produce a safe integer`);
    assert(paise > 0);
  }
});

Deno.test('timingSafeEqualHex compares correctly', () => {
  assert(timingSafeEqualHex('abcd', 'abcd'));
  assertFalse(timingSafeEqualHex('abcd', 'abce'));
  assertFalse(timingSafeEqualHex('abcd', 'abcde'));
  assertFalse(timingSafeEqualHex('', 'a'));
  assert(timingSafeEqualHex('', ''));
  assertFalse(timingSafeEqualHex('abcd', 'ABCD'), 'comparison is case sensitive');
});

Deno.test('timingSafeEqualHex rejects non-strings', () => {
  assertFalse(timingSafeEqualHex(undefined as unknown as string, 'abcd'));
  assertFalse(timingSafeEqualHex('abcd', null as unknown as string));
  assertFalse(timingSafeEqualHex(1234 as unknown as string, '1234'));
});

Deno.test('checkout signature: the genuine HMAC is accepted', async () => {
  await withEnv(
    { RAZORPAY_KEY_ID: TEST_KEY_ID, RAZORPAY_KEY_SECRET: TEST_KEY_SECRET },
    async () => {
      const orderId = 'order_test_123';
      const paymentId = 'pay_test_456';
      const signature = await hmacHex(
        TEST_KEY_SECRET,
        `${orderId}|${paymentId}`,
      );
      assert(await verifyCheckoutSignature(orderId, paymentId, signature));
    },
  );
});

Deno.test('checkout signature: tampering with the payment id is rejected', async () => {
  await withEnv(
    { RAZORPAY_KEY_ID: TEST_KEY_ID, RAZORPAY_KEY_SECRET: TEST_KEY_SECRET },
    async () => {
      const orderId = 'order_test_123';
      const paymentId = 'pay_test_456';
      const signature = await hmacHex(TEST_KEY_SECRET, `${orderId}|${paymentId}`);
      // A valid signature for a DIFFERENT payment must not verify for this one.
      const other = await hmacHex(TEST_KEY_SECRET, `${orderId}|pay_test_999`);
      assertFalse(await verifyCheckoutSignature(orderId, paymentId, other));
      assertFalse(await verifyCheckoutSignature('order_test_777', paymentId, signature));
    },
  );
});

Deno.test('checkout signature: a forged or empty signature is rejected', async () => {
  await withEnv(
    { RAZORPAY_KEY_ID: TEST_KEY_ID, RAZORPAY_KEY_SECRET: TEST_KEY_SECRET },
    async () => {
      assertFalse(await verifyCheckoutSignature('o', 'p', 'deadbeef'));
      assertFalse(await verifyCheckoutSignature('o', 'p', ''));
      assertFalse(await verifyCheckoutSignature('', 'p', 'abcd'));
      assertFalse(await verifyCheckoutSignature('o', '', 'abcd'));
    },
  );
});

Deno.test('checkout signature: uppercase hex is accepted (Razorpay is not case sensitive here)', async () => {
  await withEnv(
    { RAZORPAY_KEY_ID: TEST_KEY_ID, RAZORPAY_KEY_SECRET: TEST_KEY_SECRET },
    async () => {
      const signature = await hmacHex(TEST_KEY_SECRET, 'order_a|pay_b');
      assert(await verifyCheckoutSignature('order_a', 'pay_b', signature.toUpperCase()));
    },
  );
});

Deno.test('TEST-MODE guard refuses a live (rzp_live_) key', async () => {
  await withEnv(
    { RAZORPAY_KEY_ID: 'rzp_live_SHOULD_NEVER_BE_USED', RAZORPAY_KEY_SECRET: 'whatever' },
    async () => {
      // This is the single most important guard in the module: the brief is
      // TEST MODE ONLY, so a live key must make every payment path fail rather
      // than quietly accept real money.
      await assertRejects(
        () => verifyCheckoutSignature('o', 'p', 'abcd'),
        ConfigurationError,
      );
    },
  );
});

Deno.test('missing credentials raise ConfigurationError, not a crash', async () => {
  await withEnv({ RAZORPAY_KEY_ID: '', RAZORPAY_KEY_SECRET: '' }, async () => {
    await assertRejects(
      () => verifyCheckoutSignature('o', 'p', 'abcd'),
      ConfigurationError,
    );
  });
});

Deno.test('webhook signature: valid body verifies, tampered body does not', async () => {
  const secret = 'webhook-secret-test';
  const body = JSON.stringify({ event: 'payment.captured', payload: { payment: { entity: { id: 'pay_1' } } } });
  const signature = await hmacHex(secret, body);

  await withEnv({ RAZORPAY_WEBHOOK_SECRET: secret }, async () => {
    assert(await verifyWebhookSignature(body, signature));
    // Changing ANY byte of the body must invalidate the signature.
    assertFalse(await verifyWebhookSignature(`${body} `, signature));
    assertFalse(await verifyWebhookSignature(body.replace('pay_1', 'pay_2'), signature));
    assertFalse(await verifyWebhookSignature(body, null));
  });
});

Deno.test('webhook signature fails CLOSED when no secret is configured', async () => {
  await withEnv({ RAZORPAY_WEBHOOK_SECRET: '' }, async () => {
    // An unconfigured secret must never mean "accept everything".
    assertFalse(await verifyWebhookSignature('{"event":"payment.captured"}', 'abc'));
  });
});

Deno.test('isCaptured accepts only captured states', () => {
  assert(isCaptured({ id: 'p', order_id: 'o', status: 'captured', amount: 1, currency: 'INR' }));
  assert(isCaptured({ id: 'p', order_id: 'o', status: 'authorized', amount: 1, currency: 'INR', captured: true }));
  assertFalse(isCaptured({ id: 'p', order_id: 'o', status: 'authorized', amount: 1, currency: 'INR' }));
  assertFalse(isCaptured({ id: 'p', order_id: 'o', status: 'failed', amount: 1, currency: 'INR' }));
  assertFalse(isCaptured({ id: 'p', order_id: 'o', status: 'created', amount: 1, currency: 'INR' }));
  assertFalse(isCaptured({ id: 'p', order_id: 'o', status: 'refunded', amount: 1, currency: 'INR' }));
});
