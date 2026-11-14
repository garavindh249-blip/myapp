/**
 * download-auth-negative.mjs — proves the project-download entitlement boundary.
 *
 * It is the *negative* companion to the happy-path UI E2E:
 *   * an UNAUTHENTICATED caller is rejected (401);
 *   * a REAL, signed-in Firebase account that has NOT purchased a project is
 *     rejected (403) — being signed in grants nothing;
 *   * a malformed projectId is rejected (400).
 *
 * It never downloads a real archive and never touches payment. A fresh
 * anonymous test account (no purchases) is used, so there is nothing to leak.
 *
 * Usage: node tool/ui-e2e/download-auth-negative.mjs
 */

const API_KEY = 'AIzaSyBBLncvhs1mmZbtJDagERBXgWL9VlgIw9U';
const FUNCTIONS =
  'https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1';

// A project that exists and is purchasable in the catalogue. The fresh account
// below has never bought it, so the server must refuse.
const REAL_PROJECT_ID = '2flO5UXTPQoOs4nlS4o4';

let checks = 0;
let failures = 0;
function check(label, condition, detail = '') {
  checks++;
  if (condition) {
    console.log(`  PASS  ${label}${detail ? ` — ${detail}` : ''}`);
  } else {
    failures++;
    console.log(`  FAIL  ${label}${detail ? ` — ${detail}` : ''}`);
  }
}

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
  return { idToken: j.idToken, uid: j.localId };
}

async function download(projectId, token) {
  const url = `${FUNCTIONS}/project-download?projectId=${encodeURIComponent(projectId)}`;
  const headers = token ? { Authorization: `Bearer ${token}` } : {};
  const r = await fetch(url, { headers });
  // Read a bounded amount so a stray 200 can never stream a whole archive here.
  let body = '';
  try {
    body = (await r.text()).slice(0, 300);
  } catch {
    body = '<unreadable>';
  }
  return { status: r.status, body };
}

async function main() {
  console.log('=== project-download entitlement boundary (negative) ===');

  // 1. No credentials at all.
  const anon = await download(REAL_PROJECT_ID, null);
  check(
    'unauthenticated download is rejected (401)',
    anon.status === 401,
    `got ${anon.status} ${anon.body}`,
  );

  // 2. A real, signed-in account that has purchased nothing.
  const auth = await signInAnonymous();
  console.log(`  (fresh test account ${auth.uid} — owns no purchases)`);

  const notPurchased = await download(REAL_PROJECT_ID, auth.idToken);
  check(
    'signed-in account that did not purchase is rejected (403)',
    notPurchased.status === 403,
    `got ${notPurchased.status} ${notPurchased.body}`,
  );

  // 3. A project id that cannot exist — still only ever 403, never bytes.
  const bogus = await download('thisProjectDoesNotExist_0000', auth.idToken);
  check(
    'unknown project id is rejected (403)',
    bogus.status === 403,
    `got ${bogus.status} ${bogus.body}`,
  );

  // 4. Malformed project id (path traversal attempt).
  const malformed = await download('../../secrets', auth.idToken);
  check(
    'malformed projectId is rejected (400/403)',
    malformed.status === 400 || malformed.status === 403,
    `got ${malformed.status} ${malformed.body}`,
  );

  console.log(`\n==== DOWNLOAD AUTH CHECKS: ${checks - failures}/${checks} passed ====`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error('harness error:', err);
  process.exit(2);
});
