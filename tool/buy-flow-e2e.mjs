/**
 * buy-flow-e2e.mjs — REAL end-to-end test of the Buy -> Chat -> automatic ZIP
 * card flow, against the deployed Firebase project and Supabase Edge Functions.
 *
 * It does NOT mock anything:
 *   * It signs in a REAL Firebase Anonymous test account (the same mechanism as
 *     the app's dev-only "Skip login" button).
 *   * It reads the REAL projects a student can see.
 *   * It calls the REAL `project-auto-reply` Edge Function exactly as the
 *     Flutter Buy button does.
 *   * It reads back the REAL Firestore documents with that student's own token,
 *     so the project's security rules decide what is visible.
 *
 * The account it creates is marked `isTest: true` on `users/{uid}` so the
 * operator sweep (tool/inventory.mjs + tool/cleanup.mjs) finds it.
 *
 * WHAT IT CHECKS
 *   1. Anonymous sign-in succeeds.
 *   2. At least one published project has a valid `archive` reference.
 *   3. The Buy call returns 200 and creates the system message.
 *   4. The chat document and `chats/{uid}/messages/autoBuy_{projectId}` exist
 *      with correct senderRole/type/projectId/text.
 *   5. The card's project metadata (lastProject) is present so the UI can show
 *      the real title and price.
 *   6. A repeated Buy call does NOT create a second message and does NOT bump
 *      the unread counter again (idempotency).
 *   7. Concurrent Buy calls collapse to exactly one message and at most one
 *      unread increment.
 *   8. The message-triggered flow still works (the 403 path regressions).
 *
 * USAGE
 *   node tool/buy-flow-e2e.mjs                 # full run
 *   node tool/buy-flow-e2e.mjs --project <id>  # force a specific project
 *   node tool/buy-flow-e2e.mjs --cleanup       # delete this test account's
 *                                              # client-deletable data
 *
 * No credential is written into this file. The anonymous account has no
 * password; its refresh token is cached in `.buytest-account.json` (git-ignored)
 * only so repeated runs reuse ONE test account instead of creating one per run.
 */

import { readFileSync, writeFileSync, existsSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const ACCOUNT_FILE = join(ROOT, '.buytest-account.json');

const API_KEY = 'AIzaSyBBLncvhs1mmZbtJDagERBXgWL9VlgIw9U';
const PROJECT = 'student-project-app-4827';
const FS = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;
const FUNCTIONS =
  'https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1';

// ---------------------------------------------------------------------------
// tiny test harness
// ---------------------------------------------------------------------------
let failures = 0;
let checks = 0;

function check(label, condition, detail = '') {
  checks++;
  if (condition) {
    console.log(`  PASS  ${label}${detail ? ` — ${detail}` : ''}`);
  } else {
    failures++;
    console.log(`  FAIL  ${label}${detail ? ` — ${detail}` : ''}`);
  }
}

function section(title) {
  console.log(`\n=== ${title} ===`);
}

// ---------------------------------------------------------------------------
// Firestore value codec (REST)
// ---------------------------------------------------------------------------
function decode(v) {
  if (v === null || v === undefined) return null;
  if ('nullValue' in v) return null;
  if ('stringValue' in v) return v.stringValue;
  if ('booleanValue' in v) return v.booleanValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return v.doubleValue;
  if ('timestampValue' in v) return v.timestampValue;
  if ('mapValue' in v) {
    const o = {};
    for (const [k, val] of Object.entries(v.mapValue.fields ?? {})) o[k] = decode(val);
    return o;
  }
  if ('arrayValue' in v) return (v.arrayValue.values ?? []).map(decode);
  return null;
}

function decodeDoc(doc) {
  const out = {};
  for (const [k, v] of Object.entries(doc.fields ?? {})) out[k] = decode(v);
  return out;
}

// ---------------------------------------------------------------------------
// Auth
// ---------------------------------------------------------------------------
async function signInAnonymous() {
  const r = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${API_KEY}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ returnSecureToken: true }),
    },
  );
  const j = await r.json();
  if (!r.ok) throw new Error(`anon signup failed: ${JSON.stringify(j)}`);
  return { idToken: j.idToken, uid: j.localId, refreshToken: j.refreshToken };
}

async function refreshIdToken(refreshToken) {
  const r = await fetch(
    `https://securetoken.googleapis.com/v1/token?key=${API_KEY}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(refreshToken)}`,
    },
  );
  const j = await r.json();
  if (!r.ok) return null;
  return { idToken: j.id_token, uid: j.user_id, refreshToken: j.refresh_token };
}

/** Reuses the cached test account when possible, creates one otherwise. */
async function getTestAccount(forceNew = false) {
  if (!forceNew && existsSync(ACCOUNT_FILE)) {
    try {
      const saved = JSON.parse(readFileSync(ACCOUNT_FILE, 'utf8'));
      const refreshed = await refreshIdToken(saved.refreshToken);
      if (refreshed) {
        writeFileSync(ACCOUNT_FILE, JSON.stringify(refreshed, null, 2));
        console.log(`Reused test account ${refreshed.uid}`);
        return refreshed;
      }
    } catch {
      /* fall through to a fresh account */
    }
  }
  const fresh = await signInAnonymous();
  writeFileSync(ACCOUNT_FILE, JSON.stringify(fresh, null, 2));
  console.log(`Created test account ${fresh.uid}`);
  return fresh;
}

/** Marks the account as test data (best effort). */
async function markTestAccount(auth) {
  await fetch(`${FS}/users/${auth.uid}`, {
    method: 'PATCH',
    headers: { Authorization: `Bearer ${auth.idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      fields: {
        name: { stringValue: `BuyFlow Test ${auth.uid.slice(-4)}` },
        college: { stringValue: 'Test College' },
        department: { stringValue: 'CSE' },
        isTest: { booleanValue: true },
        createdAt: { timestampValue: new Date().toISOString() },
      },
    }),
  });
}

// ---------------------------------------------------------------------------
// Reads / calls as the student
// ---------------------------------------------------------------------------
async function listPublishedProjects(auth) {
  const r = await fetch(`${FS}:runQuery`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${auth.idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: 'projects' }],
        where: {
          fieldFilter: {
            field: { fieldPath: 'published' },
            op: 'EQUAL',
            value: { booleanValue: true },
          },
        },
        limit: 100,
      },
    }),
  });
  if (!r.ok) throw new Error(`runQuery projects failed: ${r.status} ${await r.text()}`);
  const rows = await r.json();
  return rows
    .filter((x) => x.document)
    .map((x) => ({ id: x.document.name.split('/').pop(), ...decodeDoc(x.document) }));
}

async function getDocAs(auth, path) {
  const r = await fetch(`${FS}/${path}`, {
    headers: { Authorization: `Bearer ${auth.idToken}` },
  });
  if (r.status === 404) return null;
  if (!r.ok) throw new Error(`get ${path} failed: ${r.status} ${await r.text()}`);
  return decodeDoc(await r.json());
}

async function autoReply(auth, { chatId, messageId, projectId }) {
  const r = await fetch(`${FUNCTIONS}/project-auto-reply`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${auth.idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ chatId, messageId, projectId }),
  });
  let body = null;
  try {
    body = await r.json();
  } catch {
    body = await r.text();
  }
  return { status: r.status, body };
}

/**
 * Calls the REAL `notify-push` function exactly as the Flutter client does after
 * writing a chat message. Its job is to verify the event and write the in-app
 * Notification Center row for the seller — the step that used to fail silently
 * as `bellFailed` because the in-app write used a malformed Firestore commit.
 */
async function notifyPush(auth, { chatId, messageId, type = 'chat_message' }) {
  const r = await fetch(`${FUNCTIONS}/notify-push`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${auth.idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ type, chatId, messageId }),
  });
  let body = null;
  try {
    body = await r.json();
  } catch {
    body = await r.text();
  }
  return { status: r.status, body };
}

/**
 * Calls the REAL `razorpay-create-order` function exactly as Pay to Claim does.
 * Its request body carries only the project id; the price is read server-side.
 */
async function createOrder(auth, projectId) {
  const r = await fetch(`${FUNCTIONS}/razorpay-create-order`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${auth.idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ projectId }),
  });
  let body = null;
  try {
    body = await r.json();
  } catch {
    body = await r.text();
  }
  return { status: r.status, body };
}

function replyId(projectId) {
  return `autoBuy_${projectId.replace(/[^A-Za-z0-9_-]/g, '_').slice(0, 120)}`;
}

// ---------------------------------------------------------------------------
// Cleanup
// ---------------------------------------------------------------------------
async function cleanup(auth) {
  section('Cleanup');
  // List and delete the student's own messages and the chat document.
  const chat = await getDocAs(auth, `chats/${auth.uid}`);
  if (chat) {
    const r = await fetch(`${FS}/chats/${auth.uid}/messages?pageSize=200`, {
      headers: { Authorization: `Bearer ${auth.idToken}` },
    });
    if (r.ok) {
      const body = await r.json();
      for (const doc of body.documents ?? []) {
        const id = doc.name.split('/').pop();
        const data = decodeDoc(doc);
        if (data.senderUid === auth.uid) {
          await fetch(`${FS}/chats/${auth.uid}/messages/${id}`, {
            method: 'DELETE',
            headers: { Authorization: `Bearer ${auth.idToken}` },
          });
        } else {
          console.log(`  kept (not ours): message ${id} senderRole=${data.senderRole}`);
        }
      }
    }
    await fetch(`${FS}/chats/${auth.uid}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${auth.idToken}` },
    });
    console.log('  deleted chat document + own messages');
  } else {
    console.log('  no chat document');
  }
  await fetch(`${FS}/users/${auth.uid}`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${auth.idToken}` },
  });
  rmSync(ACCOUNT_FILE, { force: true });
  console.log('  deleted users/{uid} and cached account file');
  console.log('\nNOTE: the system message cannot be deleted by a student; the');
  console.log('operator sweep (tool/inventory.mjs + tool/cleanup.mjs) removes it.');
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
async function main() {
  const argv = process.argv.slice(2);
  const auth = await getTestAccount(argv.includes('--fresh'));

  if (argv.includes('--cleanup')) {
    await cleanup(auth);
    return;
  }

  const forcedProject =
    argv.indexOf('--project') !== -1 ? argv[argv.indexOf('--project') + 1] : null;

  await markTestAccount(auth);
  console.log(`Test student uid: ${auth.uid}`);

  section('1. Discover a published project with a valid ZIP archive');
  const projects = await listPublishedProjects(auth);
  check('at least one published project is visible', projects.length > 0, `${projects.length} found`);
  const withArchive = projects.filter(
    (p) => p.archive && p.archive.fileId && p.archive.fileName && p.archive.size > 0,
  );
  for (const p of projects) {
    console.log(
      `  project ${p.id} "${p.title}" archive=${p.archive ? p.archive.fileName : 'none'} price=${p.price}`,
    );
  }
  check('at least one project has a valid archive', withArchive.length > 0 && !forcedProject);
  const project = forcedProject
    ? projects.find((p) => p.id === forcedProject)
    : withArchive[0];
  if (!project) {
    console.log('\nNo suitable project; cannot continue the Buy test.');
    return finish();
  }
  console.log(`  -> using project ${project.id} "${project.title}"`);

  const chatId = auth.uid;
  const buyMessageId = `buy_${project.id}`;
  const rId = replyId(project.id);

  section('2. Before the Buy: chat must not exist yet (fresh student)');
  const chatBefore = await getDocAs(auth, `chats/${chatId}`);
  const replyBefore = await getDocAs(auth, `chats/${chatId}/messages/${rId}`);
  console.log(`  chat exists before: ${chatBefore != null}, reply exists before: ${replyBefore != null}`);

  section('3. Click Buy (call project-auto-reply exactly as the app does)');
  const first = await autoReply(auth, {
    chatId,
    messageId: buyMessageId,
    projectId: project.id,
  });
  console.log(`  HTTP ${first.status} ${JSON.stringify(first.body)}`);
  check('Buy call returns 200', first.status === 200, `status ${first.status}`);
  check('Buy call reports created', first.body?.created === true || first.body?.reason === 'alreadyReplied');

  section('4. Verify the Firestore documents the app will read');
  const chat = await getDocAs(auth, `chats/${chatId}`);
  const reply = await getDocAs(auth, `chats/${chatId}/messages/${rId}`);
  check('chats/{uid} exists', chat != null);
  check('chats/{uid}/messages/{replyId} exists', reply != null);
  if (reply) {
    check('message senderRole == system', reply.senderRole === 'system', String(reply.senderRole));
    check('message type == system', reply.type === 'system', String(reply.type));
    check('message projectId matches', reply.projectId === project.id, String(reply.projectId));
    check(
      'message text is the required copy',
      typeof reply.text === 'string' && reply.text.includes('complete the payment'),
      JSON.stringify(reply.text),
    );
    check('message createdAt present', reply.createdAt != null);
  }
  if (chat) {
    check('chat lastProject present (so the card shows the real title)', chat.lastProject != null);
    if (chat.lastProject) {
      check('chat lastProject.id matches', chat.lastProject.id === project.id);
      check('chat lastProject.title matches', chat.lastProject.title === project.title,
        JSON.stringify(chat.lastProject.title));
      check('chat lastProject.price matches', chat.lastProject.price === project.price,
        String(chat.lastProject.price));
    } else {
      console.log('  (lastProject missing -> MessageBubble falls back to "this project" and hides the price)');
    }
    console.log(`  chat.unreadForStudent = ${chat.unreadForStudent}`);
  }

  section('5. Idempotency: a second Buy must not duplicate or double-count');
  const unreadAfterFirst = chat?.unreadForStudent ?? 0;
  const second = await autoReply(auth, { chatId, messageId: buyMessageId, projectId: project.id });
  console.log(`  HTTP ${second.status} ${JSON.stringify(second.body)}`);
  const chatAfterSecond = await getDocAs(auth, `chats/${chatId}`);
  check('second Buy returns 200', second.status === 200);
  check('second Buy is a no-op (alreadyReplied)',
    second.body?.reason === 'alreadyReplied' || second.body?.created === false,
    JSON.stringify(second.body));
  check('second Buy does not bump unreadForStudent',
    (chatAfterSecond?.unreadForStudent ?? -1) === unreadAfterFirst,
    `${unreadAfterFirst} -> ${chatAfterSecond?.unreadForStudent}`);
  const messagesAfterSecond = await listMessages(auth, chatId);
  check('exactly one system message exists',
    messagesAfterSecond.filter((m) => m.type === 'system').length === 1,
    `${messagesAfterSecond.filter((m) => m.type === 'system').length} system message(s)`);

  section('6. Concurrency: simultaneous Buy taps collapse to one message');
  const unreadBeforeConcurrent = chatAfterSecond?.unreadForStudent ?? 0;
  const concurrent = await Promise.all(
    [0, 1, 2, 3].map(() => autoReply(auth, { chatId, messageId: buyMessageId, projectId: project.id })),
  );
  console.log(`  statuses: ${concurrent.map((c) => c.status).join(', ')}`);
  check('all concurrent Buy calls return 200', concurrent.every((c) => c.status === 200));
  const chatAfterConcurrent = await getDocAs(auth, `chats/${chatId}`);
  const messagesAfterConcurrent = await listMessages(auth, chatId);
  check('still exactly one system message',
    messagesAfterConcurrent.filter((m) => m.type === 'system').length === 1,
    `${messagesAfterConcurrent.filter((m) => m.type === 'system').length} system message(s)`);
  check('unread counter did not grow under concurrency',
    (chatAfterConcurrent?.unreadForStudent ?? -1) === unreadBeforeConcurrent,
    `${unreadBeforeConcurrent} -> ${chatAfterConcurrent?.unreadForStudent}`);

  section('7. Message-triggered flow (the old 403 path) still works');
  const msgProject = projects.find((p) => p.id !== project.id) ?? project;
  const msgId = await sendProjectMessage(auth, chatId, msgProject);
  const msgTriggered = await autoReply(auth, {
    chatId,
    messageId: msgId,
    projectId: msgProject.id,
  });
  console.log(`  HTTP ${msgTriggered.status} ${JSON.stringify(msgTriggered.body)}`);
  check('message-triggered auto-reply returns 200', msgTriggered.status === 200);
  check(
    'message-triggered auto-reply was created',
    msgTriggered.body?.created === true || msgTriggered.body?.reason === 'alreadyReplied',
    JSON.stringify(msgTriggered.body),
  );
  const replyAfterMsgTrigger = await getDocAs(
    auth,
    `chats/${chatId}/messages/${replyId(msgProject.id)}`,
  );
  check(
    'message-triggered system reply exists and is correct',
    replyAfterMsgTrigger?.projectId === msgProject.id && replyAfterMsgTrigger?.type === 'system',
    JSON.stringify(replyAfterMsgTrigger?.projectId),
  );

  section('8. notify-push writes the in-app Notification Center row (bell)');
  // Reuse the student message just written in section 7: it belongs to the
  // caller and is fresh, which is exactly what notify-push verifies before it
  // writes the bell row for the seller. `bellFailed` here was the observable
  // symptom of the broken in-app commit.
  const bell = await notifyPush(auth, { chatId, messageId: msgId });
  console.log(`  HTTP ${bell.status} ${JSON.stringify(bell.body)}`);
  check('notify-push returns 200', bell.status === 200, `HTTP ${bell.status}`);
  check(
    'notify-push did not report bellFailed',
    bell.body?.reason !== 'bellFailed' && bell.body?.code !== 'bellFailed',
    JSON.stringify(bell.body),
  );
  const bellOk = bell.body?.bellWritten === true || bell.body?.inAppWritten > 0;
  check(
    'notify-push reports the in-app bell row written',
    bellOk || bell.body?.reason === 'duplicate',
    JSON.stringify({ reason: bell.body?.reason, bellWritten: bell.body?.bellWritten,
      inAppWritten: bell.body?.inAppWritten, ownerLookupFailed: bell.body?.ownerLookupFailed,
      ownerSource: bell.body?.ownerSource }),
  );

  section('9. Pay to Claim can start a Razorpay TEST order (no false 409)');
  // Regression guard: a hand-rolled decoder without a mapValue branch used to
  // decode `projects.archive` (a Firestore MAP) to null, so create-order
  // rejected EVERY project with 409 "not ready for download".
  const order = await createOrder(auth, project.id);
  console.log(`  HTTP ${order.status} ${JSON.stringify(order.body)}`);
  check('razorpay-create-order returns 200', order.status === 200, `HTTP ${order.status}`);
  check(
    'razorpay-create-order produced an order id',
    typeof order.body?.orderId === 'string' && order.body.orderId.length > 0,
    JSON.stringify(order.body?.orderId ?? order.body),
  );
  check(
    'razorpay-create-order is TEST mode (no live charge)',
    order.body?.testMode === true || order.body?.reused === true,
    JSON.stringify({ testMode: order.body?.testMode, reused: order.body?.reused }),
  );
  check(
    'razorpay-create-order amount equals the project price in paise',
    order.body?.amountPaise === project.price * 100,
    `${order.body?.amountPaise} vs ${project.price * 100}`,
  );

  return finish();
}

async function listMessages(auth, chatId) {
  const r = await fetch(`${FS}/chats/${chatId}/messages?pageSize=200`, {
    headers: { Authorization: `Bearer ${auth.idToken}` },
  });
  if (!r.ok) return [];
  const body = await r.json();
  return (body.documents ?? []).map((d) => ({ id: d.name.split('/').pop(), ...decodeDoc(d) }));
}

/** Writes a project message as the student, mimicking the app's sendProject. */
async function sendProjectMessage(auth, chatId, project) {
  const messageId = `e2e_msg_${Date.now()}`;
  const name = `projects/${PROJECT}/databases/(default)/documents/chats/${chatId}/messages/${messageId}`;
  // The message-create rule forces `createdAt == request.time`, so the field is
  // written with a REQUEST_TIME transform, exactly like the Flutter client's
  // FieldValue.serverTimestamp(). This also exercises the correct Write shape
  // (updateMask/updateTransforms/currentDocument as siblings of update).
  const r = await fetch(`${FS}:commit`, {
    method: 'POST', // :commit is a POST
    headers: { Authorization: `Bearer ${auth.idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      writes: [
        {
          update: {
            name,
            fields: {
              senderUid: { stringValue: auth.uid },
              senderRole: { stringValue: 'student' },
              type: { stringValue: 'project' },
              text: { stringValue: 'E2E test enquiry' },
              readByOther: { booleanValue: false },
              project: {
                mapValue: {
                  fields: {
                    id: { stringValue: project.id },
                    title: { stringValue: project.title },
                    price: { integerValue: String(project.price ?? 0) },
                    thumbFileId: { stringValue: '' },
                  },
                },
              },
            },
          },
          updateMask: {
            fieldPaths: [
              'senderUid',
              'senderRole',
              'type',
              'text',
              'readByOther',
              'project',
              'createdAt',
            ],
          },
          updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
          currentDocument: { exists: false },
        },
      ],
    }),
  });
  if (!r.ok) throw new Error(`sendProjectMessage failed: ${r.status} ${await r.text()}`);
  return messageId;
}

function finish() {
  console.log(`\n================ ${checks - failures}/${checks} checks passed ================`);
  if (failures > 0) process.exitCode = 1;
  else process.exitCode = 0;
}

main().catch((e) => {
  console.error('\nE2E HARNESS ERROR', e);
  process.exit(2);
});
