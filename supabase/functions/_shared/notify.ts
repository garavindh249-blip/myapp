/**
 * Best-effort in-app notification write, using the service account.
 *
 * This mirrors what `notify-push` already does for ordinary messages. It is
 * factored out here only because the automatic "Pay to Claim" reply is written
 * by a different function, and that function must not reach into a notification
 * pipeline that can throw.
 *
 * Contract for callers: this function NEVER throws. A notification that fails to
 * write is a cosmetic problem; a message that fails to write is not. Callers
 * treat a failure here as success and move on.
 *
 * The notification document id is deterministic (`chat_<chatId>_<messageId>`)
 * so a redelivered event targets its own row instead of stacking duplicates in
 * the owner's Notification Center. The write goes through the shared
 * [commit] helper, so the Firestore request shape is defined in exactly one
 * place.
 */

import { commit } from './firestore-admin.ts';
import { getOwnerUids } from './firebase-auth.ts';

/**
 * Notify the owner that something happened in a chat.
 *
 * `messageId` doubles as the dedupe key, so a redelivery of the same event
 * targets the same row.
 */
export async function notifyPush(
  type: 'chat_message',
  chatId: string,
  messageId: string,
  senderRole: string,
): Promise<void> {
  try {
    const owners = await getOwnerUids();
    if (owners.length === 0) return;

    const now = new Date();

    // Create-only: a redelivered event finds its row already present and the
    // precondition rejects the duplicate, which is the desired no-op. One row
    // per owner, so the writes never contend with each other.
    await commit(
      owners.map((uid) => ({
        path: `users/${uid}/notifications/chat_${chatId}_${messageId}`,
        fields: {
          type,
          chatId,
          messageId,
          senderRole,
          read: false,
          createdAt: now,
        },
        createIfMissing: true,
      })),
    );
  } catch {
    // Intentionally swallowed. See the contract at the top of this file.
  }
}
