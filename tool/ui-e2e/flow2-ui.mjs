// Chrome acceptance test for the two session/loading fixes, driven against the
// live `flutter run -d chrome` app over CDP:
//   * Task 7 — Messages must load automatically (no "Could not load
//     conversation" waiting on a manual Refresh).
//   * Task 9 — tapping Buy again on the same unpaid project must re-show the
//     ONE project-specific payment card, never a duplicate.
//
// Attaches to the tab flutter run opened (a second browser can't boot the app
// because of the DWDS handshake). Never reloads that tab; start it from a fresh
// `flutter run` so the app sits on the login screen.
import { chromium } from 'playwright-core';

const CDP_URL = process.env.CDP_URL || 'http://127.0.0.1:58187';
const TARGET_TITLE = process.env.TARGET_TITLE || 'Blood Donation';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const checks = [];
const check = (name, ok, detail = '') => {
  checks.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'} - ${name}${detail ? ` (${detail})` : ''}`);
};
const log = (...a) => console.log(...a);

async function nodes(page) {
  return page.$$eval('flt-semantics', (els) =>
    els
      .map((e) => {
        const r = e.getBoundingClientRect();
        const text = (e.textContent || '').trim().replace(/\s+/g, ' ');
        const aria = (e.getAttribute('aria-label') || '').trim().replace(/\s+/g, ' ');
        return {
          text,
          aria,
          name: text || aria,
          label: `${text}\n${aria}`.trim(),
          role: e.getAttribute('role') || '',
          leaf: !e.querySelector('flt-semantics'),
          cx: r.x + r.width / 2,
          cy: r.y + r.height / 2,
          w: r.width,
          h: r.height,
        };
      })
      .filter((n) => n.label && n.w > 0 && n.h > 0),
  );
}

const allLabels = async (page) => (await nodes(page)).map((n) => n.label);

async function waitNamed(page, substring, { role = null, timeout = 45000 } = {}) {
  const deadline = Date.now() + timeout;
  let seen = [];
  while (Date.now() < deadline) {
    const ns = await nodes(page);
    const matches = ns.filter(
      (n) =>
        n.label.toLowerCase().includes(substring.toLowerCase()) &&
        (role ? role.includes(n.role) : true),
    );
    if (matches.length) {
      matches.sort((a, b) => Number(b.leaf) - Number(a.leaf) || a.w * a.h - b.w * b.h);
      return matches[0];
    }
    seen = [...new Set(ns.map((n) => n.label))].slice(0, 40);
    await sleep(400);
  }
  throw new Error(`Timed out waiting for "${substring}". Visible: ${JSON.stringify(seen)}`);
}

async function clickNode(page, node, label = '') {
  log(`   [click] ${label || node.name} @ (${Math.round(node.cx)},${Math.round(node.cy)})`);
  await page.mouse.move(node.cx, node.cy);
  await sleep(80);
  await page.mouse.click(node.cx, node.cy);
}

/** Like waitNamed but returns null instead of throwing. */
async function findNamed(page, substring, { role = null, timeout = 8000 } = {}) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const ns = await nodes(page);
    const matches = ns.filter(
      (n) =>
        n.label.toLowerCase().includes(substring.toLowerCase()) &&
        (role ? role.includes(n.role) : true),
    );
    if (matches.length) {
      matches.sort((a, b) => Number(b.leaf) - Number(a.leaf) || a.w * a.h - b.w * b.h);
      return matches[0];
    }
    await sleep(300);
  }
  return null;
}

/**
 * Returns to the home shell from a pushed full-screen route (the Buy chat).
 * Prefers browser history (go_router integrates with it); falls back to the
 * header's back arrow, which has no accessible label so it is clicked by
 * position (top-left of the AppBar).
 */
async function returnToShell(page) {
  await page.goBack({ timeout: 8000 }).catch(() => {});
  await sleep(1200);
  let tab = await findNamed(page, 'Collection', { role: ['tab'], timeout: 4000 });
  if (!tab) {
    await page.mouse.click(24, 30);
    await sleep(1400);
    tab = await findNamed(page, 'Collection', { role: ['tab'], timeout: 8000 });
  }
  return tab;
}

async function waitForBoot(page, timeout = 120000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const s = await page
      .evaluate(() => ({
        view: !!document.querySelector('flutter-view, flt-glass-pane'),
        semantics: document.querySelectorAll('flt-semantics').length,
        placeholder: !!document.querySelector('flt-semantics-placeholder'),
      }))
      .catch(() => ({}));
    if (s.view || s.semantics > 0 || s.placeholder) return true;
    await sleep(500);
  }
  throw new Error('Flutter app did not boot');
}

async function enableAccessibility(page) {
  if ((await nodes(page)).length > 0) return true;
  await page.waitForSelector('flt-semantics-placeholder', { timeout: 60000 });
  await page.evaluate(() => {
    const el = document.querySelector('flt-semantics-placeholder');
    if (!el) return;
    el.style.left = '10px';
    el.style.top = '10px';
    el.style.width = '60px';
    el.style.height = '60px';
    el.style.zIndex = '999999';
  });
  const box = await page.locator('flt-semantics-placeholder').boundingBox();
  if (box) await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  const deadline = Date.now() + 30000;
  while (Date.now() < deadline) {
    if ((await nodes(page)).length > 0) return true;
    await sleep(400);
  }
  return false;
}

async function main() {
  log(`Attaching over CDP -> ${CDP_URL}`);
  const browser = await chromium.connectOverCDP(CDP_URL);
  const context = browser.contexts()[0];
  const page =
    context.pages().find((p) => /(?:127\.0\.0\.1|localhost):7357/.test(p.url())) ||
    context.pages()[0];
  await page.setViewportSize({ width: 500, height: 920 }).catch(() => {});
  log(`Using tab ${page.url()}`);

  try {
    await waitForBoot(page);
    await enableAccessibility(page);

    // Sign in if needed, and make sure we end up on the home shell. Tolerating
    // an already-signed-in app lets the flow be re-run against a live tab.
    const skip = await findNamed(page, 'Skip login', { role: ['button'], timeout: 10000 });
    if (skip) await clickNode(page, skip, 'Skip login');
    let collectionTab = await findNamed(page, 'Collection', { role: ['tab'], timeout: 12000 });
    if (!collectionTab) collectionTab = await returnToShell(page);
    check('Signed in (home shell reached)', !!collectionTab);
    if (!collectionTab) throw new Error('could not reach the home shell');

    // ---- Task 7: Messages must load on its own --------------------------
    await clickNode(page, collectionTab, 'Collection tab');
    await sleep(1500);
    const messagesTab = await waitNamed(page, 'Messages', { role: ['tab'], timeout: 15000 });
    await clickNode(page, messagesTab, 'Messages tab');
    await sleep(7000);
    let labels = await allLabels(page);
    const msgErrorVisible = labels.some((l) =>
      l.toLowerCase().includes('could not load'),
    );
    check(
      'Messages does NOT show "Could not load this conversation" on first open',
      !msgErrorVisible,
      msgErrorVisible
        ? labels.find((l) => l.toLowerCase().includes('could not load'))
        : 'no error state',
    );
    // A student's Messages tab renders their chat (the composer is always
    // present); an owner sees an inbox. Either way the screen must have
    // actually rendered content rather than a spinner/error.
    const composerVisible = labels.some((l) => l.includes('Attach') || l.includes('Send'));
    const inboxVisible = labels.some(
      (l) => l.includes('No conversations yet') || l.includes('Inbox'),
    );
    check(
      'Messages renders its content (composer or inbox) without a Refresh',
      composerVisible || inboxVisible,
      composerVisible ? 'chat composer present' : inboxVisible ? 'inbox present' : 'neither seen',
    );

    // ---- Task 9: repeated Buy re-shows the ONE card ----------------------
    await clickNode(page, collectionTab, 'Collection tab');
    await sleep(1000);
    const titleNode = await waitNamed(page, TARGET_TITLE, { timeout: 30000 });
    let ns = await nodes(page);
    let buys = ns.filter((n) => n.role === 'button' && n.label.trim().toLowerCase() === 'buy');
    buys.sort(
      (a, b) =>
        Math.hypot(a.cx - titleNode.cx, a.cy - titleNode.cy) -
        Math.hypot(b.cx - titleNode.cx, b.cy - titleNode.cy),
    );
    await clickNode(page, buys[0], `Buy #1 for "${titleNode.name}"`);
    await waitNamed(page, 'Admin', { timeout: 45000 });
    await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
    let payCount1 = (await nodes(page)).filter(
      (n) => n.role === 'button' && n.label.trim().toLowerCase() === 'pay to claim',
    ).length;
    check('First Buy shows exactly one Pay to Claim card', payCount1 === 1, `count=${payCount1}`);

    // Return to the shell from the pushed Buy chat.
    const shell = await returnToShell(page);
    check('Returned to the home shell after the first Buy', !!shell);
    await sleep(800);
    const titleNode2 = await waitNamed(page, TARGET_TITLE, { timeout: 30000 });
    ns = await nodes(page);
    buys = ns.filter((n) => n.role === 'button' && n.label.trim().toLowerCase() === 'buy');
    buys.sort(
      (a, b) =>
        Math.hypot(a.cx - titleNode2.cx, a.cy - titleNode2.cy) -
        Math.hypot(b.cx - titleNode2.cx, b.cy - titleNode2.cy),
    );
    await clickNode(page, buys[0], `Buy #2 for "${titleNode2.name}"`);
    await waitNamed(page, 'Admin', { timeout: 45000 });
    await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
    await sleep(1500);
    const finalNodes = await nodes(page);
    const payCount2 = finalNodes.filter(
      (n) => n.role === 'button' && n.label.trim().toLowerCase() === 'pay to claim',
    ).length;
    check(
      'Second Buy still shows exactly one Pay to Claim card (no duplicate)',
      payCount2 === 1,
      `count=${payCount2}`,
    );
    const adminCount = finalNodes.filter((n) => n.label.includes('Admin')).length;
    check(
      'Second Buy shows a single Admin card, not duplicated',
      adminCount <= 2,
      `admin nodes=${adminCount}`,
    );
  } catch (err) {
    check('Flow completed without throwing', false, String(err?.message || err));
    try {
      log('   [visible]', JSON.stringify(await allLabels(page)));
    } catch {}
  } finally {
    const passed = checks.filter((c) => c.ok).length;
    log(`\n==== UI CHECKS: ${passed}/${checks.length} passed ====`);
    for (const c of checks)
      log(`  ${c.ok ? 'PASS' : 'FAIL'}  ${c.name}${c.detail ? ` :: ${c.detail}` : ''}`);
    process.exit(passed === checks.length ? 0 : 1);
  }
}

main().catch((e) => {
  console.error('FATAL', e);
  process.exit(2);
});
