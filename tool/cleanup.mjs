/**
 * cleanup.mjs — deletes test data, but ONLY uids you have explicitly approved.
 *
 * SAFETY MODEL — this is the dangerous script, so it is deliberately dull:
 *
 *   1. It reads an approved-uid FILE that you created after reading
 *      tool/inventory.mjs. It never decides for itself what counts as test data.
 *   2. It refuses to run at all without BOTH an approved file AND --yes.
 *   3. It ALWAYS prints the plan before doing anything, even with --yes.
 *   4. It refuses any uid that is NOT in the approved file — no wildcards, no
 *      "everything created before a date" rules, no inference.
 *   5. It is pinned to one Firebase project and will not take a --project flag.
 *   6. It NEVER touches `projects`. Owner content is removed by hand.
 *
 * Approved file format — one uid per line. Blank lines and lines starting with
 * `#` are ignored:
 *
 *   # approved-uids.txt
 *   # reviewed 2026-10-10
 *   aBcDeFgHiJkLmNoPqR
 *   zZyYxXxWwVvUuTtSs
 *
 * Usage
 *   node tool/cleanup.mjs --file approved-uids.txt            # dry run
 *   node tool/cleanup.mjs --file approved-uids.txt --yes      # delete
 */

import { readFileSync } from 'node:fs';
import {
  loadAdmin,
  printModeHeader,
  requireYes,
  deleteInBatches,
  PROJECT_ID,
} from './_lib.mjs';

const argv = process.argv.slice(2);
const willDelete = argv.includes('--yes');

const fileIndex = argv.indexOf('--file');
const approvedFile = fileIndex !== -1 ? argv[fileIndex + 1] : null;

if (!approvedFile) {
  console.error('\ncleanup.mjs: no approved uid file given.');
  console.error('Usage: node tool/cleanup.mjs --file approved-uids.txt [--yes]');
  console.error('Create that file AFTER reviewing the output of tool/inventory.mjs.');
  process.exit(1);
}

printModeHeader('cleanup', willDelete);

// ---------------------------------------------------------------- approved
let approved;
try {
  approved = readFileSync(approvedFile, 'utf8');
} catch {
  console.error(`\nCould not read ${approvedFile}. Nothing was deleted.`);
  process.exit(1);
}

const uids = approved
  .split('\n')
  .map((line) => line.trim())
  .filter((line) => line.length > 0 && !line.startsWith('#'));

const uidSet = new Set(uids);

console.log(`\nApproved uids (${uids.length}):`);
for (const uid of uids) console.log(`  ${uid}`);

if (uids.length === 0) {
  console.error('\nThe approved file contains no uids. Nothing was deleted.');
  process.exit(1);
}

if (!requireYes(argv, 'cleanup')) process.exit(0);

// ------------------------------------------------------------------ plan
const app = await loadAdmin();
const db = app.firestore();

const plan = [];
for (const uid of uids) {
  const userDoc = await db.collection('users').doc(uid).get();
  if (!userDoc.exists) {
    console.log(`\n  ${uid}: no users/{uid} document — skipping`);
    continue;
  }

  const devices = await db.collection('users').doc(uid).collection('devices').get();
  const notifs = await db.collection('users').doc(uid).collection('notifications').get();
  const saved = await db.collection('users').doc(uid).collection('saved').get();
  const requests = await db
    .collection('requests')
    .where('uid', 'isEqualTo', uid)
    .get();

  const chatDoc = await db.collection('chats').doc(uid).get();
  const messages = chatDoc.exists
    ? await db.collection('chats').doc(uid).collection('messages').get()
    : { docs: [] };

  plan.push({
    uid,
    name: userDoc.data()?.name ?? null,
    devices: devices.docs,
    notifs: notifs.docs,
    saved: saved.docs,
    requests: requests.docs,
    chatExists: chatDoc.exists,
    // Only the messages this account SENT are deletable by the account; the
    // owner's replies stay, exactly as in-app erasure. tool/purge-orphan-chats.mjs
    // sweeps those once the user document is gone.
    ownMessages: messages.docs.filter((m) => m.data()?.senderUid === uid),
    foreignMessages: messages.docs.filter((m) => m.data()?.senderUid !== uid),
  });
}

console.log('\n================ DELETION PLAN ================');
let gDevices = 0;
let gNotifs = 0;
let gSaved = 0;
let gRequests = 0;
let gOwnMessages = 0;
let gForeignMessages = 0;

for (const p of plan) {
  console.log(`\n${p.uid}  (${p.name ?? '-'})`);
  console.log(`   devices        : ${p.devices.length}`);
  console.log(`   notifications  : ${p.notifs.length}`);
  console.log(`   saved          : ${p.saved.length}`);
  console.log(`   requests       : ${p.requests.length}`);
  console.log(`   chat document  : ${p.chatExists ? 'yes' : 'no'}`);
  console.log(`   own messages   : ${p.ownMessages.length}  <- deleted`);
  console.log(`   owner messages : ${p.foreignMessages.length}  <- KEPT, swept later`);

  gDevices += p.devices.length;
  gNotifs += p.notifs.length;
  gSaved += p.saved.length;
  gRequests += p.requests.length;
  gOwnMessages += p.ownMessages.length;
  gForeignMessages += p.foreignMessages.length;
}

console.log('\n---------------------------------------------');
console.log(`devices        : ${gDevices}`);
console.log(`notifications  : ${gNotifs}`);
console.log(`saved          : ${gSaved}`);
console.log(`requests       : ${gRequests}`);
console.log(`user documents : ${plan.length}`);
console.log(`own messages   : ${gOwnMessages}`);
console.log(`owner messages : ${gForeignMessages} (kept)`);
console.log('---------------------------------------------');

if (!willDelete) {
  console.log('\nDRY RUN. No changes were made.');
  process.exit(0);
}

// ---------------------------------------------------------------- delete
console.log('\nDeleting…');
for (const p of plan) {
  let removed = 0;
  removed += await deleteInBatches(db, p.devices);
  removed += await deleteInBatches(db, p.notifs);
  removed += await deleteInBatches(db, p.saved);
  removed += await deleteInBatches(db, p.requests);
  removed += await deleteInBatches(db, p.ownMessages);

  if (p.chatExists) {
    await db.collection('chats').doc(p.uid).delete();
  }
  await db.collection('users').doc(p.uid).delete();

  console.log(`  ${p.uid}: removed ${removed} document(s) + profile + chat`);
}

console.log(`\nDone for ${plan.length} account(s) in ${PROJECT_ID}.`);
console.log('Owner messages were left in place on purpose.');
console.log('Run:  node tool/purge-orphan-chats.mjs --yes   to sweep them.');
console.log('\nREMINDER: these Firebase Auth accounts still exist.');
console.log('Disable the Anonymous provider in the Firebase console only after');
console.log('you have finished, and delete any remaining test users there too.');