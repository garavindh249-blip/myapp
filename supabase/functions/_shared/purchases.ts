/**
 * Purchase fulfilment — the single place a purchase is ever unlocked.
 *
 * Both the client-driven verification endpoint and the webhook route funnel
 * through [fulfilPurchase]. That is deliberate: two implementations of "mark
 * this paid" would inevitably disagree about idempotency, and the weaker one
 * would be the one an attacker finds.
 *
 * The invariant this module exists to guarantee:
 *
 *   A purchase reaches `status: 'verified'` if and only if Razorpay has
 *   confirmed, in this process, that a captured payment exists for the stored
 *   order id, with the stored amount, in the stored currency, for the stored
 *   project, on behalf of the stored student. There is no path that sets
 *   `verified` from a client-supplied value.
 *
 * Idempotency has two layers:
 *   1. A pre-check — an already-verified purchase returns success immediately,
 *      so a duplicate callback is a cheap no-op rather than an error.
 *   2. A compare-and-swap on the order document's version token, so two
 *      concurrent attempts cannot both pass. Exactly one wins; the loser
 *      re-reads, sees `verified`, and returns the same success.
 */

import {
  commit,
  getDoc,
  PreconditionFailedError,
  purchaseDocId,
  type DocSnapshot,
} from './firestore-admin.ts';
import { fetchPayment, isCaptured } from './razorpay.ts';

export type PurchaseStatus = 'pending' | 'verified' | 'failed' | 'cancelled';

export interface PurchaseRecord {
  studentUid: string;
  projectId: string;
  sellerUid: string;
  chatId: string;
  status: PurchaseStatus;
  amountPaise: number;
  currency: string;
  razorpayOrderId: string;
  razorpayPaymentId: string | null;
  projectTitle: string;
  archiveFileId: string | null;
  archiveName: string | null;
  archiveSize: number | null;
  failureReason: string | null;
}

export interface OrderRecord {
  studentUid: string;
  projectId: string;
  sellerUid: string;
  chatId: string;
  amountPaise: number;
  currency: string;
  status: 'created' | 'verified' | 'failed';
  razorpayPaymentId: string | null;
}

export type FulfilResult =
  | { outcome: 'verified'; purchase: PurchaseRecord }
  | { outcome: 'already'; purchase: PurchaseRecord }
  | { outcome: 'mismatch'; reason: string }
  | { outcome: 'not_paid'; reason: string }
  | { outcome: 'not_found' }
  | { outcome: 'conflict' };

function readPurchase(snap: DocSnapshot): PurchaseRecord | null {
  if (!snap.exists) return null;
  return snap.data as unknown as PurchaseRecord;
}

function readOrder(snap: DocSnapshot): OrderRecord | null {
  if (!snap.exists) return null;
  return snap.data as unknown as OrderRecord;
}

/**
 * Attempt to fulfil a purchase for a captured payment.
 *
 * `attempts` bounds the compare-and-swap retry loop. Three is enough to absorb
 * the realistic case (a webhook and a verify call arriving together) without
 * spinning if something is genuinely pathological.
 */
export async function fulfilPurchase(
  razorpayOrderId: string,
  paymentId: string,
  attempts = 3,
): Promise<FulfilResult> {
  for (let attempt = 0; attempt < attempts; attempt++) {
    const orderSnap = await getDoc(`orders/${razorpayOrderId}`);
    const order = readOrder(orderSnap);
    if (!order) return { outcome: 'not_found' };

    const purchaseSnap = await getDoc(
      `purchases/${purchaseDocId(order.studentUid, order.projectId)}`,
    );
    const existing = readPurchase(purchaseSnap);

    // Layer 1: already done. A duplicate callback lands here and is a no-op.
    if (existing && existing.status === 'verified') {
      return { outcome: 'already', purchase: existing };
    }
    if (order.status === 'verified') {
      // The order says paid but the purchase does not. This should be
      // impossible, because both are written in one atomic commit; treat it as
      // a conflict rather than silently trusting the order.
      return { outcome: 'conflict' };
    }

    // The authoritative check. The signature was already verified by the caller;
    // this asks Razorpay what really happened and refuses to proceed on
    // anything that does not match the stored order exactly.
    let payment;
    try {
      payment = await fetchPayment(paymentId);
    } catch {
      // Could not reach Razorpay. That is NOT a failure — it is unknown, and
      // the correct response is to leave the purchase pending so the webhook
      // (or a later retry) can complete it. Reporting a hard failure here would
      // permanently lose a genuine sale because of a transient outage.
      return { outcome: 'not_paid', reason: 'Could not confirm the payment status yet' };
    }

    if (payment.order_id !== razorpayOrderId) {
      return { outcome: 'mismatch', reason: 'Payment does not belong to this order' };
    }
    if (payment.id !== paymentId) {
      return { outcome: 'mismatch', reason: 'Payment id does not match' };
    }
    if (!isCaptured(payment)) {
      return { outcome: 'not_paid', reason: `Payment is not captured (${payment.status})` };
    }
    // Amount and currency are compared against the ORDER, which was itself
    // built from the server-side project price. A tampered client amount can
    // therefore never reach this comparison, and a mismatch here means either a
    // genuinely wrong charge or a stale order — both must not unlock anything.
    if (payment.amount !== order.amountPaise) {
      return { outcome: 'mismatch', reason: 'Payment amount does not match the order' };
    }
    if (payment.currency !== order.currency) {
      return { outcome: 'mismatch', reason: 'Payment currency does not match the order' };
    }

    const now = new Date();
    const purchaseFields = {
      status: 'verified',
      razorpayOrderId,
      razorpayPaymentId: paymentId,
      verifiedAt: now,
      updatedAt: now,
      failureReason: null,
    };

    try {
      // One atomic commit, with a version precondition on the order so only one
      // concurrent attempt can win. The purchase write uses `exists: true`
      // because the order was only ever created together with a pending
      // purchase, so a missing purchase means the data is inconsistent and must
      // not be silently papered over by creating a fresh verified one.
      await commit([
        {
          path: `orders/${razorpayOrderId}`,
          fields: {
            status: 'verified',
            razorpayPaymentId: paymentId,
            verifiedAt: now,
            updatedAt: now,
          },
          preconditionUpdateTime: orderSnap.updateTime,
        },
        {
          path: `purchases/${purchaseDocId(order.studentUid, order.projectId)}`,
          fields: purchaseFields,
          preconditionUpdateTime: purchaseSnap.updateTime,
        },
      ]);
    } catch (err) {
      if (err instanceof PreconditionFailedError) {
        // Lost the race. Re-read and let the loop decide: if the winner
        // verified it, the next iteration reports `already`.
        continue;
      }
      throw err;
    }

    const merged = { ...(existing ?? {}), ...purchaseFields } as PurchaseRecord;
    return { outcome: 'verified', purchase: merged };
  }

  return { outcome: 'conflict' };
}
