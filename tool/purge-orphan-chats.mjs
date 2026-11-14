/**
 * purge-orphan-chats.mjs — removes chat messages left behind by an erased
 * account.
 *
 * WHY THIS EXISTS.
 *
 * When a student deletes their account, the app removes:
 *   - the chat document  chats/{uid}
 *   - the messages THEY sent  chats/{uid}/messages/*
 *
 * It deliberately does NOT remove the OWNER's replies, because the Firestore
 * rules refuse to let a student delete somebody else's message — and forcing
 * it would mean handing a student delete rights over the owner's data, which
 * is exactly what "delete my own data" must never do.
 *
 * The result is that a few owner messages survive with no chat document above
 * them. They are unreachable through the app (the read rule needs the chat, and
 * the chat is gone), but they are still personal data sitting in Firestore.
 * This script is the honest, automated half of the cleanup; the privacy policy
 * and delete-account page state that conversation records are cleared within
 * 7 days.
 *
 * SAFETY.
 *   - DRY RUN by default. Nothing is deleted without --yes.
 *   - Pinned to one Firebase project; refuses any other.
 *   - Only touches a chat document whose parent users/{uid} document does NOT
 *     exist. A chat whose student is still registered is NEVER reported and
 *     NEVER touched, so running this against a healthy database is a no-op.
 *
 * Usage:
 *   node tool/purge-orphan-chats.mjs                    # list only
 *   node tool/purge-orphan-chats.mjs --yes              # delete the listed messages
 *   node tool/purge-orphan-chats.mjs --yes --older-than 7d
 */

import { loadAdmin, printModeHeader, requireYes, deleteInBatches, PROJECT_ID } from './_lib.mjs';

const argv = process.argv.slice(2);
const willDelete = argv.includes('--yes');

printModeHeader('purge-orphan-chats', willDelete);

/** '--older-than 7d' -> milliseconds. Default 0 so a fresh run shows everything. */
function parseOlderThan() {
  const i = argv.indexOf('--older-than');
  if (i === -1 || !argv[i + 1]) return 0;
  const raw = String(argv[i + 1]).toLowerCase();
  const m = raw.match(/^(\d+)([dhm])$/);
  if (!m) return 0;
  const n = Number(m[1]);
  const unit = { d: 86400000, h: 3600000, m: 60000 }[m[2]];
  return n * unit;
}

const olderThanMs = parseOlderThan();
const cutoff = Date.now() - olderThanMs;

const app = await loadAdmin();
const db = app.firestore();

console.log('\nScanning chats…\n');

const chats = await db.collection('chats').get();
const now = new Date();
const orphans = [];
let liveChats = 0;

for (const chat of chats.docs) {
  const uid = chat.id;

  // A chat id IS the student's uid. If the user document still exists, the
  // account is alive and this chat is NOT an orphan.
  const userDoc = await db.collection('users').doc(uid).get();
  if (userDoc.exists) {
    liveChats++;
    continue;
  }

  const messages = await db.collection('chats').doc(uid).collection('messages').get();
  const toDelete = messages.docs.filter((m) => {
    if (olderThanMs === 0) return true;
    const at = m.data().createdAt;
    const ts = at && typeof at.toMillis === 'function' ? at.toMillis() : null;
    // A message with no timestamp is treated as old, so it can never be
    // stranded forever by a missing field.
    return ts === null || ts <= cutoff;
  });

  if (toDelete.length === 0) continue;

  const senders = {};
  for (const m of toDelete) {
    const role = m.data().senderRole ?? 'unknown';
    senders[role] = (senders[role] ?? 0) + 1;
  }

  orphans.push({ uid, messages: toDelete, senders });
}

console.log(`chats total      : ${chats.size}`);
console.log(`live (user exists): ${liveChats}`);
console.log(`orphan chats      : ${orphans.length}`);
console.log(`orphan messages   : ${orphans.reduce((n, o) => n + o.messages.length, 0)}`);

if (orphans.length === 0) {
  console.log('\nNothing to purge. No change made.');
  process.exit(0);
}

console.log('\n--- ORPHAN CHATS ---');
for (const o of orphans) {
  const breakdown = Object.entries(o.senders).map(([k, v]) => `${k}:${v}`).join(' ');
  console.log(`  chats/${o.uid}  messages=${o.messages.length}  [${breakdown}]`);
}

if (!requireYes(argv, 'purge-orphan-chats')) {
  process.exit(0);
}

let total = 0;
for (const o of orphans) {
  total += await deleteInBatches(db, o.messages);
  // The chat document itself is removed too. Its parent user document is
  // already gone by definition, so nothing legitimate is lost with it.
  await db.collection('chats').doc(o.uid).delete();
  console.log(`  deleted chats/${o.uid} and ${o.messages.length} message(s)`);
}

console.log(`\nDone. ${total} message(s) deleted across ${orphans.length} chat(s).`);
console.log(`Project: ${PROJECT_ID}   Finished at ${now.toISOString()}`);