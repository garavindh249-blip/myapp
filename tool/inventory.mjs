/**
 * inventory.mjs — READ ONLY. Lists every document that looks like test data.
 *
 * This script NEVER writes and NEVER deletes. It exists so you can read the
 * list and approve it before tool/cleanup.mjs removes anything.
 *
 * WHAT IT FINDS
 *   users        : isTest == true  (accounts made by the removed Skip login)
 *                  email == null   (anonymous accounts, same thing)
 *                  no name/college (half-finished profile signups)
 *   requests     : every request belonging to one of those users
 *   chats        : the chat document and message count for each
 *   devices      : push tokens registered by those users
 *   notifications: in-app rows for those users
 *   projects     : titles/descriptions containing test/demo/sample/lorem, so
 *                  you can decide separately (they are owner data, so they are
 *                  NEVER touched by cleanup.mjs automatically)
 *
 * HOW TO RUN
 *   gcloud auth application-default login
 *   npm i -D firebase-admin
 *   node tool/inventory.mjs                 # human-readable
 *   node tool/inventory.mjs --json out.json # machine-readable
 *
 * See tool/_lib.mjs for the two supported credential sources. No key file is
 * ever read from inside this project folder.
 */

import { writeFileSync } from 'node:fs';
import { loadAdmin, printModeHeader, PROJECT_ID } from './_lib.mjs';

const argv = process.argv.slice(2);
const jsonIndex = argv.indexOf('--json');

printModeHeader('inventory (read only, cannot delete)', false);

const app = await loadAdmin();
const db = app.firestore();

const TEST_WORDS = /test|demo|sample|lorem|asdf|abc123|xxx/i;

// ---------------------------------------------------------------- users
const usersSnap = await db.collection('users').get();
const testUsers = [];

for (const doc of usersSnap.docs) {
  const d = doc.data() || {};
  const reasons = [];
  if (d.isTest === true) reasons.push('isTest == true');
  if (!d.email) reasons.push('no email (anonymous)');
  if (!d.name || !d.college) reasons.push('incomplete profile');

  if (reasons.length > 0) {
    testUsers.push({
      uid: doc.id,
      reasons,
      name: d.name ?? null,
      college: d.college ?? null,
      email: d.email ?? null,
      createdAt: d.createdAt?.toDate?.()?.toISOString?.() ?? null,
    });
  }
}

const testUids = new Set(testUsers.map((u) => u.uid));

// ------------------------------------------------------- requests + chats
const requestsSnap = await db.collection('requests').get();
const testRequests = requestsSnap.docs.filter((d) => testUids.has(d.data()?.uid));

const chatsSnap = await db.collection('chats').get();
const testChats = [];
for (const chat of chatsSnap.docs) {
  if (!testUids.has(chat.id)) continue;
  const msgs = await db.collection('chats').doc(chat.id).collection('messages').get();
  testChats.push({ uid: chat.id, messages: msgs.size });
}

// ------------------------------------------------------ devices + notifs
let deviceTotal = 0;
let notificationTotal = 0;
for (const uid of testUids) {
  const devices = await db.collection('users').doc(uid).collection('devices').get();
  const notifs = await db.collection('users').doc(uid).collection('notifications').get();
  deviceTotal += devices.size;
  notificationTotal += notifs.size;
}

// ------------------------------------------------------------- projects
const projectsSnap = await db.collection('projects').get();
const suspectProjects = [];
for (const doc of projectsSnap.docs) {
  const d = doc.data() || {};
  const blob = `${d.title ?? ''} ${d.shortDescription ?? ''} ${d.description ?? ''}`;
  if (TEST_WORDS.test(blob)) {
    suspectProjects.push({
      id: doc.id,
      title: d.title ?? null,
      published: d.published ?? null,
      createdBy: d.createdBy ?? null,
    });
  }
}

// --------------------------------------------------------------- output
const summary = {
  project: PROJECT_ID,
  generatedAt: new Date().toISOString(),
  totals: {
    usersInDatabase: usersSnap.size,
    testUsers: testUsers.length,
    testRequests: testRequests.length,
    testChats: testChats.length,
    testChatMessages: testChats.reduce((n, c) => n + c.messages, 0),
    testDeviceTokens: deviceTotal,
    testNotifications: notificationTotal,
    suspectProjects: suspectProjects.length,
  },
  testUsers,
  testRequests: testRequests.map((d) => ({
    id: d.id,
    uid: d.data()?.uid ?? null,
    title: d.data()?.title ?? null,
    createdAt: d.data()?.createdAt?.toDate?.()?.toISOString?.() ?? null,
  })),
  testChats,
  suspectProjects,
  protected: {
    note:
      'Projects created by the owner are NOT in scope for cleanup.mjs. ' +
      'Delete any you want removed by hand in the Firebase console.',
    totalProjects: projectsSnap.size,
  },
};

if (jsonIndex !== -1 && argv[jsonIndex + 1]) {
  const path = argv[jsonIndex + 1];
  writeFileSync(path, JSON.stringify(summary, null, 2));
  console.log(`\nJSON written to ${path}`);
  console.log('No data was modified.');
  process.exit(0);
}

console.log('\n================ INVENTORY (read only) ================');
console.log(`Project            : ${PROJECT_ID}`);
console.log(`Generated          : ${summary.generatedAt}`);
console.log('------------------------------------------------------');
console.log(`users in database  : ${summary.totals.usersInDatabase}`);
console.log(`TEST USERS         : ${summary.totals.testUsers}`);
console.log(`their requests     : ${summary.totals.testRequests}`);
console.log(`their chats        : ${summary.totals.testChats}`);
console.log(`their messages     : ${summary.totals.testChatMessages}`);
console.log(`their device tokens: ${summary.totals.testDeviceTokens}`);
console.log(`their notifications: ${summary.totals.testNotifications}`);
console.log(`suspect projects   : ${summary.totals.suspectProjects}`);
console.log('------------------------------------------------------');

if (testUsers.length === 0) {
  console.log('\nNo test users found.');
} else {
  console.log('\n--- TEST USERS (candidates for deletion) ---');
  for (const u of testUsers) {
    console.log(`  ${u.uid}`);
    console.log(`      name=${u.name ?? '-'} college=${u.college ?? '-'}`);
    console.log(`      reasons: ${u.reasons.join(', ')}`);
  }
}

if (suspectProjects.length > 0) {
  console.log('\n--- PROJECTS THAT MAY BE TEST CONTENT ---');
  console.log('    (cleanup.mjs will NOT delete these — they are owner data)');
  for (const p of suspectProjects) {
    console.log(`  ${p.id}  "${p.title}"  published=${p.published}`);
  }
}

console.log('\nNext step: review the list above, then create the approved uid file');
console.log('and run tool/cleanup.mjs with --yes.');
console.log('No data was modified by this script.');