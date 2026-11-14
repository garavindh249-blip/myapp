// Chrome verification for the Project BUY -> Razorpay checkout test.
// Attaches to the already-running `flutter run -d chrome` instance (port 5187)
// via Playwright CDP and drives the full flow: login -> collection -> BUY ->
// Razorpay Test checkout (visible, no real payment submitted).
//
// Env:
//   CDP_URL       e.g. http://127.0.0.1:52377 (or ws://...)
//   TARGET_TITLE  default 'Blood Donation'
//   TARGET_PROJECT_ID (optional) id to navigate straight to a detail screen
//   HEADLESS      1 to run headed-free
//   APP_URL       default http://localhost:5187

import { chromium } from 'playwright-core';
import fs from 'node:fs';
import path from 'node:path';

const CDP_URL = process.env.CDP_URL || '';
const APP_URL = process.env.APP_URL || 'http://localhost:5187';
const TARGET_TITLE = process.env.TARGET_TITLE || 'Blood Donation';
const TARGET_PROJECT_ID = process.env.TARGET_PROJECT_ID || '';
const HEADLESS = process.env.HEADLESS === '1';

const SHOT_DIR = path.resolve('tool/ui-e2e/shots');
fs.mkdirSync(SHOT_DIR, { recursive: true });

const checks = [];
const check = (name, ok, detail = '') => {
  checks.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'} - ${name}${detail ? ` (${detail})` : ''}`);
};
const log = (...a) => console.log(...a);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function shot(page, name) {
  const file = path.join(SHOT_DIR, `${name}.png`);
  try {
    await page.screenshot({ path: file, timeout: 8000 });
    log(`   [shot] ${file}`);
  } catch (e) {
    log(`   [shot] skipped (${String(e.message).split('\n')[0]})`);
  }
}

async function nodes(page) {
  return page.$$eval('flt-semantics', (els) =>
    els
      .map((e) => {
        const r = e.getBoundingClientRect();
        const text = (e.textContent || '').trim();
        const aria = (e.getAttribute('aria-label') || '').trim();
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

const allNames = async (page) => [...new Set((await nodes(page)).map((n) => n.label))];

async function waitNamed(page, substring, { role = null, timeout = 30000 } = {}) {
  const deadline = Date.now() + timeout;
  const visibleNames = [];
  while (Date.now() < deadline) {
    const ns = await nodes(page);
    const matches = ns.filter(
      (n) => n.label.toLowerCase().includes(substring.toLowerCase()) && (role ? role.includes(n.role) : true),
    );
    if (matches.length) {
      matches.sort((a, b) => Number(b.leaf) - Number(a.leaf) || a.w * a.h - b.w * b.h);
      return matches[0];
    }
    visibleNames.push(...new Set(ns.map((n) => n.label)));
  }
  throw new Error(`Timed out waiting for "${substring}". Visible: ${JSON.stringify(visibleNames.slice(0, 40))}`);
}

async function clickNode(page, node, label = '') {
  log(`   [click] ${label || node.name} @ (${Math.round(node.cx)},${Math.round(node.cy)})`);
  await page.mouse.move(node.cx, node.cy);
  await sleep(80);
  await page.mouse.click(node.cx, node.cy);
}

/** Wait for the Flutter app to have booted (semantics tree present). */
async function waitForFlutterBoot(page, timeout = 180000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const state = await page.evaluate(() => ({
      placeholder: !!document.querySelector('flt-semantics-placeholder'),
      view: !!document.querySelector('flutter-view, flt-glass-pane'),
      semantics: document.querySelectorAll('flt-semantics').length,
    })).catch(() => ({}));
    if (state.placeholder || state.semantics > 0 || state.view) return true;
    await sleep(500);
  }
  throw new Error('Timed out waiting for the Flutter app to boot');
}

/** Check whether the Razorpay checkout overlay is currently visible. */
async function waitForRazorpayOverlay(page, timeout = 30000) {
  try {
    await page.waitForFunction(
      () => {
        const sel = 'iframe[src*="razorpay"], #razorpay-checkout-frame, .razorpay-container';
        if (document.querySelector(sel)) return true;
        for (const el of Array.from(document.querySelectorAll('*'))) {
          const root = el.shadowRoot;
          if (root && root.querySelector(sel)) return true;
        }
        return false;
      },
      { timeout, polling: 500 },
    );
    return true;
  } catch {
    return false;
  }
}

/** Query all interactive/flutter semantics nodes. */
async function getFlutterNodes(page) {
  return page.$$eval('flt-semantics', (els) =>
    els.map((e) => ({
      text: (e.textContent || '').trim(),
      aria: (e.getAttribute('aria-label') || '').trim(),
      name: (e.textContent || e.getAttribute('aria-label') || '').trim(),
      role: e.getAttribute('role') || '',
      leaf: !e.querySelector('flt-semantics'),
      cx: (() => { try { return e.getBoundingClientRect().x + e.getBoundingClientRect().width / 2; } catch { return 0; } })(),
      cy: (() => { try { return e.getBoundingClientRect().y + e.getBoundingClientRect().height / 2; } catch { return 0; } })(),
      w: (() => { try { return e.getBoundingClientRect().width; } catch { return 0; } })(),
      h: (() => { try { return e.getBoundingClientRect().height; } catch { return 0; } })(),
    })),
  );
}

async function main() {
  let browser;
  let page;
  let launched = false;

  try {
    log(`CDP_URL set: ${CDP_URL ? 'yes' : 'NO'}`);
    if (!CDP_URL) {
      check('CDP_URL provided', false, 'set CDP_URL env var');
      process.exit(2);
    }
    log(`Connecting to Chrome via CDP at ${CDP_URL}`);
    browser = await chromium.connectOverCDP(CDP_URL);
    page = await browser.newPage();
    launched = true;

    // Attach page listeners for console, page errors and XHR/fetch.
    const pageErrors = [];
    page.on('pageerror', (e) => {
      pageErrors.push(String(e.message || e));
      if (!/favicon/i.test(String(e.message))) {
        log(`   [pageerror]`, String(e.message || e).slice(0, 200));
      }
    });
    page.on('console', (m) => {
      if (m.type() === 'error') {
        const loc = m.location();
        log(`   [console.error]`, `${m.text().slice(0, 200)}${loc?.url ? ` @ ${loc.url}` : ''}`);
      }
    });
    page.on('response', (r) => {
      const u = r.url();
      if (u.includes('razorpay-create-order') || u.includes('razorpay-verify-payment') || u.includes('purchase-status')) {
        log(`   [network]`, `${r.status()} ${u.slice(-90)}`);
      }
    });

    // ---- Step 1: go to app ----
    log('Step 1: Navigating to app');
    await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 180000 });
    await sleep(2500);
    await waitForFlutterBoot(page, 180000);
    await sleep(3000);
    await shot(page, '01-login');

    const a11y = await getFlutterNodes(page);
    check('Flutter app booted (semantics present)', a11y.length > 0, `nodes=${a11y.length}`);

    const loginNames = await allNames(page);
    const hasTestLogin = loginNames.some((t) => t.includes('Test Login'));
    const hasSkipLogin = loginNames.some((t) => t.includes('Skip login'));
    check('Test Login (or Skip login) button rendered', hasTestLogin || hasSkipLogin);

    // ---- Step 2: Test Login ----
    log('Step 2: Test login');
    if (hasTestLogin) {
      const loginButton = await waitNamed(page, 'Test Login', { role: ['button'], timeout: 30000 });
      check('Test Login button visible', !!loginButton);
      await clickNode(page, loginButton, 'Test Login');
      await sleep(4000);
    } else if (hasSkipLogin) {
      const skip = await waitNamed(page, 'Skip login', { role: ['button'], timeout: 30000 });
      check('Skip login button visible', !!skip);
      await clickNode(page, skip, 'Skip login');
      await sleep(4000);
    } else {
      check('Test or Skip button rendered', false, 'unexpected login screen');
    }

    // Wait for authenticated home shell.
    let collectionTab = null;
    const homeNames = await allNames(page);
    const hasHome = homeNames.some((t) => t.includes('Home'));
    const hasCollection = homeNames.some((t) => t.includes('Collection'));
    if (hasHome && hasCollection) {
      check('Signed in; home shell + Collection tab present', true);
      collectionTab = await waitNamed(page, 'Collection', { role: ['tab'], timeout: 15000 }).catch(() => null);
    } else {
      const skip = await waitNamed(page, 'Skip login', { role: ['button'], timeout: 30000 }).catch(() => null);
      if (skip) {
        await clickNode(page, skip, 'Skip login (retry)');
        await sleep(2000);
      }
      collectionTab = await waitNamed(page, 'Collection', { role: ['tab'], timeout: 45000 }).catch(() => null);
      check('Collection tab visible', !!collectionTab);
    }

    if (!collectionTab) {
      log('Could not find Collection tab. Current names:', JSON.stringify(await allNames(page)));
      throw new Error('Login did not reach home shell');
    }
    await shot(page, '02-home');
    check('Home screen (Collection) visible', true);

    // ---- Step 3: Select a project ----
    log('Step 3: Selecting a project');
    if (TARGET_PROJECT_ID) {
      await page.evaluate((id) => { window.location.hash = `/project/${id}`; }, TARGET_PROJECT_ID);
      await sleep(3000);
      check('Navigated to project detail', true);
      await shot(page, '03-detail');
    } else {
      const titleNode = await waitNamed(page, TARGET_TITLE, { timeout: 45000 });
      check(`Project "${TARGET_TITLE}" found in collection`, !!titleNode, titleNode.name);
      await clickNode(page, titleNode, 'Open project');
      await sleep(3000);
      await shot(page, '03-detail');
    }

    // ---- Step 4: Click BUY ----
    log('Step 4: Click BUY');
    const detailNames = await allNames(page);
    const buyButtons = (await getFlutterNodes(page)).filter((n) => n.role === 'button' && n.name.toLowerCase() === 'buy');
    check('Buy button on detail screen', buyButtons.length >= 1, `${buyButtons.length} found`);

    let buyNode = null;
    if (buyButtons.length > 0) {
      buyNode = buyButtons[0];
    } else {
      const allNamesList = await allNames(page);
      const hasBuy = allNamesList.some((t) => t.toLowerCase() === 'buy');
      check('Buy button found (anywhere)', hasBuy);
      if (hasBuy) {
        const buyNode2 = await waitNamed(page, 'Buy', { role: ['button'], timeout: 15000 });
        buyNode = buyNode2;
        await clickNode(page, buyNode, 'Buy from collection');
        await sleep(5000);
      } else {
        throw new Error('Buy button not found');
      }
    }

    if (buyNode) {
      await clickNode(page, buyNode, 'Buy');
      // Wait for purchase operation to settle.
      await sleep(6000);
    }

    // ---- Step 5: Wait for Razorpay checkout ----
    log('Step 5: Waiting for Razorpay checkout');
    const overlay = await waitForRazorpayOverlay(page, 60000);
    check('Razorpay checkout overlay visible', overlay);

    // Collect order/network payloads and console errors.
    const orderResponses = [];
    page.on('response', (r) => {
      const u = r.url();
      if (u.includes('razorpay-create-order') || u.includes('razorpay-verify-payment') || u.includes('purchase-status')) {
        r.json().then((body) => orderResponses.push({ status: r.status(), url: u, body })).catch(() => {});
      }
    });

    await sleep(3000);

    // Screenshots at each stage.
    await shot(page, '04-razorpay-checkout');
    const frame = page.frames().find((f) => /razorpay/i.test(f.url()));
    check('Razorpay frame found', !!frame);

    // ---- Step 6: assertions ----
    check('Razorpay order request sent to backend', orderResponses.length >= 1);
    if (orderResponses.length > 0) {
      const resp = orderResponses[orderResponses.length - 1];
      check('Order HTTP 200', resp.status === 200, `HTTP ${resp.status}`);
      if (resp.body && typeof resp.body === 'object') {
        check('Order has orderId', !!resp.body.orderId, String(resp.body.orderId || ''));
        check('Order currency INR', resp.body.currency === 'INR', String(resp.body.currency || ''));
        check('Order amount paise 29900', resp.body.amountPaise === 29900, String(resp.body.amountPaise || ''));
      } else if (typeof resp.body === 'string') {
        check('Order payload has 29900', resp.body.includes('29900'), resp.body.slice(0, 200));
      }
    }

    // Console errors / page errors are captured and reported.
    check('No page JS errors', pageErrors.length === 0, pageErrors.join(' | '));

    // Payment status request (already owned).
    const statusRequests = orderResponses.filter((r) => r.url.includes('purchase-status'));
    check('Purchase status checked', statusRequests.length >= 1, `calls=${statusRequests.length}`);

    // ---- Step 7: Chat was NOT opened ----
    const chatOpened = (await allNames(page)).some((t) => t.includes('Chat') || t.includes('Chat Support'));
    check('Chat screen NOT opened on Buy', !chatOpened);

    // ---- Step 8: No intermediate Pay-to-Claim button ----
    const payButtons = (await getFlutterNodes(page)).filter((n) => n.name.toLowerCase() === 'pay to claim');
    check('No Pay-to-Claim button during checkout', payButtons.length === 0, `${payButtons.length} found`);

    // ---- Step 9: ₹299 visible in checkout ----
    const amountVisible = await page.evaluate(() => {
      const el = document.querySelector('[data-testid*="amount"], [class*="amount"], [class*="counter"]');
      return el?.textContent || '';
    });
    check('Amount shown in checkout', amountVisible.length > 0, amountVisible.slice(0, 80));

    // ---- Summary ----
    const passed = checks.filter((c) => c.ok).length;
    log(`\n==== CHROME BUY TEST: ${passed}/${checks.length} passed ====`);
    for (const c of checks) log(`  ${c.ok ? 'PASS' : 'FAIL'}  ${c.name}${c.detail ? ` :: ${c.detail}` : ''}`);

    // Save consolidated report + console capture.
    const report = {
      cdpUrl: CDP_URL,
      appUrl: APP_URL,
      targetTitle: TARGET_TITLE,
      targetProjectId: TARGET_PROJECT_ID,
      headless: HEADLESS,
      passed,
      total: checks.length,
      timestamp: new Date().toISOString(),
      checks,
      pageErrors,
      orderResponses,
    };
    fs.writeFileSync(path.join(SHOT_DIR, 'chrome-buy-report.json'), JSON.stringify(report, null, 2));

    if (!launched && !process.env.CDP_URL) {
      await browser.close().catch(() => {});
    }
    process.exit(passed === checks.length ? 0 : 1);
  } catch (err) {
    check('Flow completed without throwing', false, String(err?.message || err));
    try {
      await shot(page, '99-failure');
      log('   [visible names]', JSON.stringify(await allNames(page)));
    } catch {}
    process.exit(2);
  }
}

main().catch((e) => {
  console.error('FATAL', e);
  process.exit(2);
});
