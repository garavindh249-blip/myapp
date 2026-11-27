/**
 * Firestore security rules tests — EMULATOR ONLY.
 *
 * Run with:
 *   cd tool/rules-test
 *   npm install
 *   npm test
 *
 * The npm script pins `--project demo-studentproject`. The `demo-` prefix is
 * the Firestore emulator's guarantee that a run can never be pointed at real
 * data: the emulator refuses production project ids. Do NOT change it to
 * `student-project-app-4827`.
 *
 * Fixtures are written with the ADMIN context (bypasses rules), exactly the
 * way the app's own service-account code does, so every test starts from a
 * known shape and then exercises the CLIENT rules.
 */

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
// ESM mocha does NOT expose these as globals; they must be imported.
import { before, after, beforeEach, afterEach, describe, it } from 'mocha';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { serverTimestamp, writeBatch, increment } from 'firebase/firestore';

/**
 * `createdAt == request.time` is a real rule in this file, so a client-created
 * message must use the real server-timestamp sentinel. Writing a plain `Date`
 * here would fail on that clause for reasons unrelated to what each test is
 * actually asserting, which is exactly how a rules test starts lying to you.
 *
 * The standalone `serverTimestamp()` is used rather than
 * `FieldValue.serverTimestamp()`: in the firebase 10.14.1 build installed here
 * the static method is undefined, and the two produce the same sentinel.
 */
const requestTime = () => serverTimestamp();

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = join(here, '..', '..', '..');

const RULES = readFileSync(join(repoRoot, 'firestore.rules'), 'utf8');

// Keep in sync with `isOwner()` in firestore.rules and `ownerEmails` in
// lib/constants/project_constants.dart.
const OWNER_EMAILS = [
  'garavindh249@gmail.com',
  'testing1213@gmail.com',
];

const OWNER_EMAIL = OWNER_EMAILS[0];

const ownerCtx = (testEnv) =>
  testEnv.authenticatedContext('owner-uid-1', { email: OWNER_EMAIL, email_verified: true });

const studentCtx = (testEnv, uid = 'student-a') =>
  testEnv.authenticatedContext(uid, { email: `${uid}@example.com`, email_verified: true });

const anonCtx = (testEnv) => testEnv.authenticatedContext('anon-1');

// Every test body works through a context's `.firestore()`, which is what the
// CLIENT SDK would use — i.e. subject to the rules under test.
const dbAs = (ctx) => ctx.firestore();

const userDoc = (uid, over = {}) => ({
  name: `Student ${uid}`,
  college: 'Test College',
  department: 'CSE',
  email: `${uid}@example.com`,
  photoUrl: null,
  isTest: true,
  createdAt: new Date('2026-01-01T00:00:00Z'),
  ...over,
});

const requestDoc = (uid, over = {}) => ({
  uid,
  studentName: `Student ${uid}`,
  college: 'Test College',
  department: 'CSE',
  email: `${uid}@example.com`,
  title: 'Test request',
  description: 'Please build this',
  finalSubmissionDate: new Date('2026-06-01T00:00:00Z'),
  status: 'New',
  chatId: uid,
  seenByOwner: false,
  createdAt: new Date('2026-01-01T00:00:00Z'),
  updatedAt: new Date('2026-01-01T00:00:00Z'),
  ...over,
});

const chatDoc = (uid, over = {}) => ({
  studentUid: uid,
  studentName: `Student ${uid}`,
  college: 'Test College',
  department: 'CSE',
  createdAt: new Date('2026-01-01T00:00:00Z'),
  updatedAt: new Date('2026-01-01T00:00:00Z'),
  unreadForOwner: 0,
  unreadForStudent: 0,
  ...over,
});

const messageDoc = (over = {}) => ({
  senderUid: 'student-a',
  senderRole: 'student',
  type: 'text',
  text: 'hello',
  createdAt: new Date('2026-01-01T00:00:00Z'),
  readByOther: false,
  ...over,
});

const projectDoc = (over = {}) => ({
  title: 'Test project',
  shortDescription: 'short',
  description: 'long',
  category: 'Python',
  projectType: 'College Project',
  price: 100,
  websiteUrl: '',
  createdBy: 'owner-uid-1',
  available: true,
  published: true,
  ...over,
});

let testEnv;

/**
 * `@firebase/rules-unit-testing` v3 exposes `.firestore()` on the CONTEXT
 * returned by `authenticatedContext()` / `unauthenticatedContext()`, not on the
 * environment. The environment only offers `withSecurityRulesDisabled()` for
 * fixture setup and `clearFirestore()`.
 */
const firestoreFor = (ctx) => ctx.firestore();

/** Seeds fixtures with rules bypassed, exactly like the app's service account. */
async function seedFixtures() {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = firestoreFor(ctx);

    await db.collection('users').doc('owner-uid-1').set(userDoc('owner-uid-1', { isTest: false, email: OWNER_EMAIL }));
    await db.collection('users').doc('student-a').set(userDoc('student-a'));
    await db.collection('users').doc('student-b').set(userDoc('student-b'));
    await db.collection('users').doc('student-a').collection('saved').doc('p1').set({ projectId: 'p1' });
    await db.collection('users').doc('student-a').collection('devices').doc('dev_1').set({ token: 'tok' });
    await db.collection('users').doc('student-a').collection('notifications').doc('n1').set({ type: 'message' });

    await db.collection('requests').doc('req-a').set(requestDoc('student-a'));
    await db.collection('requests').doc('req-b').set(requestDoc('student-b'));

    await db.collection('chats').doc('student-a').set(chatDoc('student-a'));
    await db.collection('chats').doc('student-b').set(chatDoc('student-b'));

    await db.collection('chats').doc('student-a').collection('messages').doc('m-from-student')
      .set(messageDoc({ senderUid: 'student-a', senderRole: 'student' }));
    await db.collection('chats').doc('student-a').collection('messages').doc('m-from-owner')
      .set(messageDoc({ senderUid: 'owner-uid-1', senderRole: 'owner' }));

    await db.collection('projects').doc('p1').set(projectDoc());
    await db.collection('projects').doc('p2').set(projectDoc({ published: false }));
  });
}

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-studentproject',
    firestore: { rules: RULES },
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await seedFixtures();
});

afterEach(async () => {
  await testEnv.clearFirestore();
});

describe('Step 9 account erasure rules', () => {
  it('#1  student A cannot delete student B request', async () => {
    await assertFails(dbAs(studentCtx(testEnv)).collection('requests').doc('req-b').delete());
  });

  it('#2  student A CAN delete own request', async () => {
    await assertSucceeds(dbAs(studentCtx(testEnv)).collection('requests').doc('req-a').delete());
  });

  it('#3  owner cannot delete any request', async () => {
    await assertFails(dbAs(ownerCtx(testEnv)).collection('requests').doc('req-a').delete());
  });

  it('#4  student A CAN delete own chat', async () => {
    await assertSucceeds(dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').delete());
  });

  it('#5  student A cannot delete student B chat', async () => {
    await assertFails(dbAs(studentCtx(testEnv)).collection('chats').doc('student-b').delete());
  });

  it('#6  owner cannot delete any chat', async () => {
    await assertFails(dbAs(ownerCtx(testEnv)).collection('chats').doc('student-a').delete());
  });

  it('#7  student A cannot delete the OWNER message in own chat', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('m-from-owner').delete(),
    );
  });

  it('#8  student A CAN delete own message', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('m-from-student').delete(),
    );
  });

  it('#9  owner CANNOT delete own users doc (isSelfErasure excludes owner)', async () => {
    await assertFails(dbAs(ownerCtx(testEnv)).collection('users').doc('owner-uid-1').delete());
  });

  it('#10 student A CAN delete own users doc', async () => {
    await assertSucceeds(dbAs(studentCtx(testEnv)).collection('users').doc('student-a').delete());
  });

  it('#11 student A cannot delete student B subcollection documents', async () => {
    const db = dbAs(studentCtx(testEnv));
    await assertFails(db.collection('users').doc('student-b').collection('saved').doc('p1').delete());
    await assertFails(db.collection('users').doc('student-b').collection('devices').doc('dev_1').delete());
    await assertFails(db.collection('users').doc('student-b').collection('notifications').doc('n1').delete());
  });

  it('#12 student CANNOT create a projects document', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('projects').doc('injected').set(projectDoc({ createdBy: 'student-a' })),
    );
  });

  it('#13 owner CAN create a projects document', async () => {
    await assertSucceeds(
      dbAs(ownerCtx(testEnv)).collection('projects').doc('new-owner-project').set(projectDoc()),
    );
  });

  it('#extras  anonymous caller cannot erase anything', async () => {
    const db = dbAs(anonCtx(testEnv));
    await assertFails(db.collection('users').doc('student-a').delete());
    await assertFails(db.collection('requests').doc('req-a').delete());
    await assertFails(db.collection('chats').doc('student-a').delete());
  });

  it('#extras  student A can still erase OWN subcollections', async () => {
    const db = dbAs(studentCtx(testEnv));
    await assertSucceeds(db.collection('users').doc('student-a').collection('saved').doc('p1').delete());
    await assertSucceeds(db.collection('users').doc('student-a').collection('devices').doc('dev_1').delete());
    await assertSucceeds(db.collection('users').doc('student-a').collection('notifications').doc('n1').delete());
  });

  it('#extras  owner can still read every request/chat and moderate messages', async () => {
    const db = dbAs(ownerCtx(testEnv));
    await assertSucceeds(db.collection('requests').doc('req-a').get());
    await assertSucceeds(db.collection('chats').doc('student-a').get());
    await assertSucceeds(db.collection('chats').doc('student-a').collection('messages').doc('m-from-student').delete());
  });

  it('#extras  a student cannot read an unpublished project', async () => {
    await assertFails(dbAs(studentCtx(testEnv)).collection('projects').doc('p2').get());
  });

  /**
   * REGRESSION GUARD for the Firestore EMULATOR quirk below.
   *
   * When a DELETE rule compares `resource.data.<key>` against
   * `request.auth.uid`, the emulator reports "evaluation error at Lx:y ...
   * false for 'delete'". Isolated probing (rule subsets, one expression each)
   * showed:
   *
   *   - the SAME comparison on a document that MATCHES (allow path) succeeds;
   *   - `resource.data.uid` alone, and `resource.exists`, behave normally;
   *   - only the comparison on a non-matching delete logs the diagnostic.
   *
   * An evaluation error is fail-CLOSED in Firestore — it denies — so this is
   * the safe direction and cannot become a bypass. What WOULD break the app is
   * an error on the ALLOW path, so that is what this test pins down: a student
   * deleting their own real, fully-populated documents must still succeed.
   */
  it('#extras  ALLOW path survives: student erases their own full document set', async () => {
    const db = dbAs(studentCtx(testEnv));
    await assertSucceeds(db.collection('requests').doc('req-a').delete());
    await assertSucceeds(db.collection('chats').doc('student-a').delete());
    await assertSucceeds(db.collection('users').doc('student-a').delete());
  });

  it('#extras  ALLOW path survives: owner still moderates a message', async () => {
    await assertSucceeds(
      dbAs(ownerCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('m-from-student').delete(),
    );
  });
});

/**
 * Payment rules.
 *
 * The invariant under test: NO client, of any kind, can create or modify an
 * order or a purchase. Both collections are written exclusively by the service
 * account, which bypasses rules. A client that could write either one could
 * unlock a paid ZIP without paying.
 */
describe('Payment rules — orders and purchases are server-only', () => {
  const purchaseId = 'student-a__p1';

  const purchaseDoc = (over = {}) => ({
    studentUid: 'student-a',
    projectId: 'p1',
    sellerUid: 'owner-uid-1',
    chatId: 'student-a',
    status: 'pending',
    amountPaise: 10000,
    currency: 'INR',
    razorpayOrderId: 'order_test_1',
    ...over,
  });

  const orderDoc = (over = {}) => ({
    studentUid: 'student-a',
    projectId: 'p1',
    amountPaise: 10000,
    currency: 'INR',
    status: 'created',
    ...over,
  });

  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = firestoreFor(ctx);
      await db.collection('purchases').doc(purchaseId).set(purchaseDoc());
      await db.collection('orders').doc('order_test_1').set(orderDoc());
    });
  });

  it('P1  a client CANNOT create a verified purchase', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('purchases').doc('forged__p2').set(
        purchaseDoc({ projectId: 'p2', status: 'verified' }),
      ),
    );
  });

  it('P2  a client CANNOT promote a pending purchase to verified', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('purchases').doc(purchaseId)
        .update({ status: 'verified' }),
    );
  });

  it('P3  a client CANNOT change the amount of a purchase', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('purchases').doc(purchaseId)
        .update({ amountPaise: 1 }),
    );
  });

  it('P4  a client CANNOT delete a purchase', async () => {
    await assertFails(dbAs(studentCtx(testEnv)).collection('purchases').doc(purchaseId).delete());
  });

  it('P5  a client CANNOT create an order', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('orders').doc('order_forged').set(orderDoc()),
    );
  });

  it('P6  a client CANNOT mark an order as captured', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('orders').doc('order_test_1')
        .update({ status: 'captured' }),
    );
  });

  it('P7  the owner CANNOT forge a purchase either', async () => {
    // The seller must never be able to manufacture a sale, either.
    await assertFails(
      dbAs(ownerCtx(testEnv)).collection('purchases').doc('owner__p1').set(
        purchaseDoc({ studentUid: 'owner-uid-1', status: 'verified' }),
      ),
    );
  });

  it('P8  a student CAN read their own purchase', async () => {
    await assertSucceeds(dbAs(studentCtx(testEnv)).collection('purchases').doc(purchaseId).get());
  });

  it('P9  a student CANNOT read another student purchase', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await firestoreFor(ctx).collection('purchases').doc('student-b__p1')
        .set(purchaseDoc({ studentUid: 'student-b' }));
    });
    await assertFails(dbAs(studentCtx(testEnv, 'student-b')).collection('purchases').doc(purchaseId).get());
  });

  it('P10 a student CANNOT list the whole purchases collection', async () => {
    // Read rules are keyed on `resource.data.studentUid`, which the rules engine
    // cannot prove for an unfiltered collection query, so the query is refused
    // outright rather than silently returning only the caller's rows.
    await assertFails(dbAs(studentCtx(testEnv)).collection('purchases').get());
  });

  it('P11 the owner CAN read purchases (needs them to see who bought what)', async () => {
    await assertSucceeds(dbAs(ownerCtx(testEnv)).collection('purchases').doc(purchaseId).get());
  });

  it('P12 an anonymous caller CANNOT read a purchase', async () => {
    await assertFails(dbAs(anonCtx(testEnv)).collection('purchases').doc(purchaseId).get());
  });

  // The My Purchases screen lists `purchases` with a single `studentUid`
  // equality filter. That is the ONLY collection-query shape the read rule can
  // prove (P10 shows the unfiltered one is refused), so these two pin the exact
  // query the app issues: allowed for the caller's own uid, refused for anyone
  // else's.

  it('P13 a student CAN list their OWN purchases with a studentUid filter', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('purchases')
        .where('studentUid', '==', 'student-a').get(),
    );
  });

  it('P14 a student CANNOT list ANOTHER student purchases with a studentUid filter', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await firestoreFor(ctx).collection('purchases').doc('student-b__p1')
        .set(purchaseDoc({ studentUid: 'student-b' }));
    });
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('purchases')
        .where('studentUid', '==', 'student-b').get(),
    );
  });
});

/**
 * Field-ownership hardening.
 *
 * Each of these is a bug that was live before this change: the rule looked
 * correct at a glance but left a client-writable path to a protected field.
 */
describe('Field-ownership hardening', () => {
  it('H1  a student CANNOT inject quotedPrice at request CREATE time', async () => {
    // The create rule used `hasAll`, which bounds nothing, so `quotedPrice` —
    // a field the UPDATE rule deliberately reserves for the owner — could be
    // pre-set by the student and rendered as a real quote.
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('requests').doc('forged-quote').set(
        requestDoc('student-a', { quotedPrice: 0 }),
      ),
    );
  });

  it('H2  a student CANNOT point chatId at another student', async () => {
    // `chatId` is what the owner UI navigates to, so a forged value would send
    // the owner into a different student's conversation.
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('requests').doc('forged-chat').set(
        requestDoc('student-a', { chatId: 'student-b' }),
      ),
    );
  });

  it('H3  a student MAY still create a request with their OWN chatId', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('requests').doc('ok-chat').set(
        requestDoc('student-a', { chatId: 'student-a' }),
      ),
    );
  });

  it('H4  a student CANNOT still create a request with NO chatId (legacy client)', async () => {
    // Guards the `hasOnly` change against regressing the existing create flow.
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('requests').doc('ok-nochat').set(requestDoc('student-a')),
    );
  });

  it('H5  a student CANNOT impersonate the owner via lastSenderRole', async () => {
    // The owner inbox decides who spoke last from this field, so an
    // unconstrained write let a student render their message as the owner's.
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a')
        .update({ lastSenderRole: 'owner' }),
    );
  });

  it('H6  a student CAN still set lastSenderRole to student (the normal path)', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a')
        .update({ lastSenderRole: 'student' }),
    );
  });

  it('H7  a user CANNOT write an arbitrary field onto their own profile', async () => {
    // `role` / `isAdmin` / `isOwner` are not trusted today, but `isTest` IS
    // client-writable and drives the operator cleanup script's selection.
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('users').doc('student-a')
        .update({ role: 'admin' }),
    );
  });

  it('H8  a user CAN still write their own legitimate profile fields', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('users').doc('student-a')
        .update({ college: 'New College' }),
    );
  });

  it('H9  a student CANNOT attach arbitrary extra keys to a chat message', async () => {
    // `hasAll` on message create allowed any extra top-level field.
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('forged')
        .set({
          senderUid: 'student-a',
          senderRole: 'student',
          type: 'text',
          text: 'hi',
          createdAt: requestTime(),
          readByOther: false,
          isAdmin: true,
        }),
    );
  });

  it('H10 a client CANNOT forge a system (automatic) reply', async () => {
    // The automatic "Thank you for your interest!" message is written only by
    // the service account. A client must never be able to produce one.
    await assertFails(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('fake-system')
        .set({
          senderUid: 'student-a',
          senderRole: 'system',
          type: 'system',
          text: 'Thank you for your interest!',
          createdAt: requestTime(),
          readByOther: false,
        }),
    );
  });

  it('H11 an OWNER cannot forge a system reply either', async () => {
    await assertFails(
      dbAs(ownerCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('fake-system-2')
        .set({
          senderUid: 'owner-uid-1',
          senderRole: 'system',
          type: 'system',
          text: 'Thank you for your interest!',
          createdAt: requestTime(),
          readByOther: false,
        }),
    );
  });

  it('H12 an owner cannot save a project with a malformed archive', async () => {
    await assertFails(
      dbAs(ownerCtx(testEnv)).collection('projects').doc('bad-archive').set(
        projectDoc({ archive: { fileId: '', fileName: 'x.zip', size: 0 } }),
      ),
    );
  });

  it('H13 an owner CAN save a project with a well-formed archive', async () => {
    await assertSucceeds(
      dbAs(ownerCtx(testEnv)).collection('projects').doc('good-archive').set(
        projectDoc({
          archive: { fileId: 'abc123', fileName: 'index.zip', size: 1024, mime: 'application/zip' },
        }),
      ),
    );
  });

  it('H14 an owner CAN still save a project with NO archive (legacy)', async () => {
    await assertSucceeds(
      dbAs(ownerCtx(testEnv)).collection('projects').doc('no-archive').set(projectDoc()),
    );
  });
});

/**
 * Regression guards for the legitimate flows this change must not break.
 */
describe('Existing flows still work', () => {
  it('E1  a student can read a published project', async () => {
    await assertSucceeds(dbAs(studentCtx(testEnv)).collection('projects').doc('p1').get());
  });

  it('E2  a student can list published projects', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('projects').where('published', '==', true).get(),
    );
  });

  it('E3  a student can send a normal text message', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('m-ok')
        .set({
          senderUid: 'student-a',
          senderRole: 'student',
          type: 'text',
          text: 'Hello',
          createdAt: requestTime(),
          readByOther: false,
        }),
    );
  });

  it('E4  a student can send a message carrying a project card', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('m-proj')
        .set({
          senderUid: 'student-a',
          senderRole: 'student',
          type: 'project',
          text: 'I want this project',
          createdAt: requestTime(),
          readByOther: false,
          project: { id: 'p1', title: 'Demo', price: 100, thumbFileId: '' },
        }),
    );
  });

  it('E5  a student can mark a message read', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('chats').doc('student-a').collection('messages').doc('m-from-owner')
        .update({ readByOther: true }),
    );
  });

  it('E6  a student can still save a project to their saved list', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv)).collection('users').doc('student-a').collection('saved').doc('p2')
        .set({ projectId: 'p2' }),
    );
  });
});

/**
 * REGRESSION — the Buy-first chat with no `unreadForOwner`.
 *
 * `project-auto-reply`'s Buy flow used to *create* `chats/{uid}` with a
 * server-side merge that wrote `unreadForStudent` but NOT `unreadForOwner`.
 * The chat update rule then read `resource.data.unreadForOwner`, which ERRORS on
 * an absent field, so EVERY later student write on that chat (the message-send
 * batch, mark-read, Edit Profile) was refused with PERMISSION_DENIED and the
 * message never reached the owner. These tests pin the repaired behaviour: an
 * absent counter is treated as zero, and the one-per-message bound still holds.
 */
describe('Buy-first chat missing unreadForOwner (regression)', () => {
  // Exactly the field set `project-auto-reply` wrote before the fix.
  const buyFirstChat = (uid, over = {}) => ({
    studentUid: uid,
    lastMessageText: 'Thank you for your interest!',
    lastMessageAt: new Date('2026-01-01T00:00:00Z'),
    lastSenderRole: 'owner',
    unreadForStudent: 1,
    updatedAt: new Date('2026-01-01T00:00:00Z'),
    ...over,
  });

  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = firestoreFor(ctx);
      await db.collection('users').doc('student-c').set(userDoc('student-c'));
      // Deliberately NO `unreadForOwner`.
      await db.collection('chats').doc('student-c').set(buyFirstChat('student-c'));
    });
  });

  it('R1  a student CAN send a message (message + chat update in one batch)', async () => {
    const db = dbAs(studentCtx(testEnv, 'student-c'));
    const batch = writeBatch(db);
    batch.set(db.collection('chats').doc('student-c').collection('messages').doc('m-buyfirst'), {
      senderUid: 'student-c',
      senderRole: 'student',
      type: 'text',
      text: 'hello owner',
      createdAt: requestTime(),
      readByOther: false,
    });
    // The same merge `ChatRepository.writeChatDocument` performs on an existing
    // chat: increment the OTHER side's counter.
    batch.set(
      db.collection('chats').doc('student-c'),
      {
        lastMessageText: 'hello owner',
        lastSenderRole: 'student',
        lastMessageAt: requestTime(),
        updatedAt: requestTime(),
        unreadForOwner: increment(1),
      },
      { merge: true },
    );
    await assertSucceeds(batch.commit());
  });

  it('R2  a student CAN mark-read a chat missing unreadForOwner', async () => {
    await assertSucceeds(
      dbAs(studentCtx(testEnv, 'student-c')).collection('chats').doc('student-c')
        .set({ unreadForStudent: 0, updatedAt: requestTime() }, { merge: true }),
    );
  });

  it('R3  the one-per-write bound on unreadForOwner still holds (no weakening)', async () => {
    await assertFails(
      dbAs(studentCtx(testEnv, 'student-c')).collection('chats').doc('student-c')
        .set({ unreadForOwner: 2, updatedAt: requestTime() }, { merge: true }),
    );
  });

  it('R4  an absent counter is only writable as its implied value +1', async () => {
    // From an absent (treated-as-0) counter, setting it to 1 is allowed…
    await assertSucceeds(
      dbAs(studentCtx(testEnv, 'student-c')).collection('chats').doc('student-c')
        .set({ unreadForOwner: 1, updatedAt: requestTime() }, { merge: true }),
    );
  });
});

/**
 * REGRESSION — a SECOND message in a chat whose owner counter is already >0.
 *
 * `ChatRepository.writeChatDocument` uses `increment()` once the chat exists, so
 * the owner counter goes 1 -> 2. The update rule must compare the POST-increment
 * value against the stored one. If the rule reads the counter with `get()` (which
 * does not resolve the `increment()` transform) instead of direct field access,
 * this legitimately fails and no follow-up message ever reaches the owner.
 */
describe('Follow-up message increments the owner counter', () => {
  const cid = 'student-d';
  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = firestoreFor(ctx);
      await db.collection('users').doc(cid).set(userDoc(cid));
      await db.collection('chats').doc(cid).set(chatDoc(cid, { unreadForOwner: 1 }));
    });
  });

  it('R5  a student CAN send a message when unreadForOwner is already 1', async () => {
    const db = dbAs(studentCtx(testEnv, cid));
    const batch = writeBatch(db);
    batch.set(db.collection('chats').doc(cid).collection('messages').doc('m-second'), {
      senderUid: cid,
      senderRole: 'student',
      type: 'text',
      text: 'second message',
      createdAt: requestTime(),
      readByOther: false,
    });
    batch.set(
      db.collection('chats').doc(cid),
      {
        lastMessageText: 'second message',
        lastSenderRole: 'student',
        lastMessageAt: requestTime(),
        updatedAt: requestTime(),
        unreadForOwner: increment(1),
      },
      { merge: true },
    );
    await assertSucceeds(batch.commit());
  });
});

/**
 * Every address in OWNER_EMAILS must pass `isOwner()`, and an address that is
 * NOT in the list must not. This pins the multi-admin list in firestore.rules:
 * a typo'd or missing address here is exactly how a second admin silently
 * loses owner access in production.
 */
describe('Multi-admin owner list', () => {
  const ownerCtxWithEmail = (testEnv, email, uid = 'owner-uid-x') =>
    testEnv.authenticatedContext(uid, { email, email_verified: true });

  OWNER_EMAILS.forEach((email, i) => {
    it(`O${i}  ${email} can create a project (isOwner() == true)`, async () => {
      await assertSucceeds(
        dbAs(ownerCtxWithEmail(testEnv, email, `owner-uid-${i}`))
          .collection('projects')
          .doc(`owner-project-${i}`)
          .set(projectDoc({ createdBy: `owner-uid-${i}` })),
      );
    });
  });

  it(`O${OWNER_EMAILS.length}  an UNLISTED email is denied (isOwner() == false)`, async () => {
    await assertFails(
      dbAs(ownerCtxWithEmail(testEnv, 'not-an-admin@example.com', 'owner-uid-x'))
        .collection('projects')
        .doc('intruder-project')
        .set(projectDoc({ createdBy: 'owner-uid-x' })),
    );
  });
});

/**
 * Guest (unauthenticated) access to PUBLISHED projects.
 *
 * `unauthenticatedContext()` is a truly anonymous caller: in the rules
 * `request.auth` is null. The relaxed read rule lets such a caller read ONLY
 * published projects (the public Explore grid + detail). Unpublished projects,
 * an unfiltered collection listing, and every write stay denied.
 */
describe('Guest (unauthenticated) access to projects', () => {
  const guest = () => dbAs(testEnv.unauthenticatedContext());

  it('G1  a guest CAN read a published project', async () => {
    await assertSucceeds(guest().collection('projects').doc('p1').get());
  });

  it('G2  a guest CAN list published projects (the app watchPublished query)', async () => {
    await assertSucceeds(
      guest().collection('projects').where('published', '==', true).get(),
    );
  });

  it('G3  a guest CANNOT read an unpublished project', async () => {
    await assertFails(guest().collection('projects').doc('p2').get());
  });

  it('G4  a guest CANNOT create a project', async () => {
    await assertFails(
      guest().collection('projects').doc('guest-created').set(
        projectDoc({ createdBy: 'owner-uid-1' }),
      ),
    );
  });

  it('G5  a guest CANNOT update a project', async () => {
    await assertFails(guest().collection('projects').doc('p1').update({ price: 1 }));
  });

  it('G6  a guest CANNOT delete a project', async () => {
    await assertFails(guest().collection('projects').doc('p1').delete());
  });

  it('G7  a guest CANNOT list ALL projects (unpublished must not leak)', async () => {
    // An unfiltered read would have to prove the rule for EVERY document,
    // including the unpublished p2, which the relaxed rule does not satisfy
    // for a guest. So a guest must not be able to enumerate the collection.
    await assertFails(guest().collection('projects').get());
  });

  it('G8  owner writes are preserved (create, update, delete)', async () => {
    const db = dbAs(ownerCtx(testEnv));
    await assertSucceeds(db.collection('projects').doc('g8-owner').set(projectDoc()));
    await assertSucceeds(db.collection('projects').doc('g8-owner').update({ price: 200 }));
    await assertSucceeds(db.collection('projects').doc('g8-owner').delete());
  });
});