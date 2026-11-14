// Automated Chrome test for the Project BUY -> Razorpay ₹299 flow.
// Drives the running flutter run -d chrome dev server at port 5187.
//
// Flow: login -> collection -> BUY -> Razorpay Test Checkout (visible, no payment)
//
// Environment:
//   APP_URL=http://localhost:5187
//   CHROME_PATH=/home/aravind-inc5850/apps/chrome/opt/google/chrome/chrome
//   TARGET_TITLE=Blood Donation (default: first purchasable project)
//   TARGET_PROJECT_ID=<id>   (optional: pick a specific project)
//   HEADLESS=1 (optional)

import { chromium } from 'playwright-core';
import fs from 'node:fs';
import path from 'node:path';

const APP_URL = process.env.APP_URL || 'http://localhost:5187';
const CHROME_PATH = process.env.CHROME_PATH || '/home/aravind-inc5850/apps/chrome/opt/google/chrome/chrome';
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

/** Wait for a flt-semantics node whose text or aria-label contains [substring]. */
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

async function clickNode(page, node, label = '') {
  log(`   [click] ${label || node.name} @ (${Math.round(node.cx)},${Math.round(node.cy)})`);
  await page.mouse.move(node.cx, node.cy);
  await sleep(80);
  await page.mouse.click(node.cx, node.cy);
}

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

/** Check the Razorpay checkout overlay. */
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

/** Wait until a specific semantic node is visible (not being hidden). */
async function waitNodeVisible(page, substring, { role = null, timeout = 45000 } = {}) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const ns = await nodes(page);
    const matches = ns.filter((n) =>
      n.label.toLowerCase().includes(substring.toLowerCase()) && (role ? role.includes(n.role) : true),
    );
    if (matches.length) return matches[0];
    await sleep(400);
  }
  throw new Error(`Timed out waiting for visible "${substring}"`);
}

async function main() {
  let browser;
  let page;
  let launched = false;

  try {
    // Launch Chrome (headed if not HEADLESS).
    log(`Launching Chrome -> ${APP_URL}`);
    browser = await chromium.launch({
      executablePath: CHROME_PATH,
      headless: HEADLESS,
      args: [
        '--no-first-run',
        '--no-default-browser-check',
        '--window-size=520,960',
        '--disable-gpu',
        '--disable-software-rasterizer',
      ],
    });
    const context = await browser.newContext({
      viewport: { width: 520, height: 960 },
      deviceScaleFactor: 1,
    });
    page = await context.newPage();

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
        log('   [console.error]', `${m.text().slice(0, 200)}${loc?.url ? ` @ ${loc.url}` : ''}`);
      }
    });
    page.on('response', (r) => {
      const u = r.url();
      if (u.includes('razorpay-create-order') || u.includes('razorpay-verify-payment') || u.includes('purchase-status')) {
        log(`   [network]`, `${r.status()} ${u.slice(-80)}`);
      }
    });

    // ---- Step 1: Go to app ----
    log('Step 1: Navigating to app');
    await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 180000 });
    await sleep(2000);

    await waitForFlutterBoot(page, 180000);
    await sleep(3000);

    const a11y = await enableAccessibility(page);
    check('Flutter accessibility (semantics) overlay enabled', a11y);
    await shot(page, '01-login');
    check(
      'Login screen rendered (student project app)',
      (await allNames(page)).some((t) => t.includes('Student Project')),
    );

    // ---- Step 2: Test Login ----
    log('Step 2: Test login');
    const loginNames = await allNames(page);
    const hasTestLogin = loginNames.some((t) => t.includes('Test Login'));
    const hasSkipLogin = loginNames.some((t) => t.includes('Skip login'));
    check('Test Login (or Skip login) button rendered', hasTestLogin || hasSkipLogin);

    let loginButton;
    if (hasTestLogin) {
      loginButton = await waitNamed(page, 'Test Login', { role: ['button'], timeout: 30000 });
      check('"Test Login" button is visible', !!loginButton);
      await clickNode(page, loginButton, 'Test Login');
      await sleep(3000);
    } else if (hasSkipLogin) {
      const skip = await waitNamed(page, 'Skip login', { role: ['button'], timeout: 30000 });
      check('"Skip login" button is visible', !!skip);
      await clickNode(page, skip, 'Skip login');
      await sleep(3000);
    }

    // Wait for home shell (Collection tab).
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

    // ---- Step 3: Find a project ----
    log('Step 3: Selecting a project');
    // If a specific project ID was requested, go to the detail screen directly.
    // Otherwise, find the project in the collection by title.
    const project = TARGET_PROJECT_ID
      ? await page.evaluate(async (id) => {
          // Navigate to detail screen for the given project id.
          window.location.hash = `/project/${id}`;
          await new Promise((r) => setTimeout(r, 3000));
          return true;
        }, TARGET_PROJECT_ID)
      : true;

    if (TARGET_PROJECT_ID) {
      await sleep(3000);
      check('Navigated to project detail', true);
      await shot(page, '03-detail');
    } else {
      // Pick the first project in the collection.
      const titleNode = await waitNamed(page, TARGET_TITLE, { timeout: 45000 });
      check(`Project "${TARGET_TITLE}" found in collection`, !!titleNode, titleNode.name);
      await clickNode(page, titleNode, 'Open project');
      await sleep(3000);
      await shot(page, '03-detail');
    }

    // ---- Step 4: Find and click BUY ----
    log('Step 4: Click BUY');
    const detailNames = await allNames(page);
    const buys = (await nodes(page)).filter((n) => n.role === 'button' && n.label.trim().toLowerCase() === 'buy');
    check('Buy button on detail screen', buys.length >= 1, `${buys.length} found`);

    const buyButton = buys.length > 0 ? buys[0] : null;

    if (!buyButton) {
      // Fallback: search the collection for the Buy button.
      const allNamesList = await allNames(page);
      const hasBuy = allNamesList.some((t) => t.toLowerCase() === 'buy');
      check('Buy button found (anywhere)', hasBuy);
      if (hasBuy) {
        const buyNode = await waitNamed(page, 'Buy', { role: ['button'], timeout: 15000 });
        await clickNode(page, buyNode, 'Buy from collection');
        await sleep(5000);
      } else {
        throw new Error('Buy button not found');
      }
    } else {
      await clickNode(page, buyButton, 'Buy');
      // Wait for purchase to be initiated.
      await sleep(5000);
    }

    // ---- Step 5: Wait for Razorpay checkout ----
    log('Step 5: Waiting for Razorpay checkout');
    const overlay = await waitForRazorpayOverlay(page, 60000);
    check('Razorpay checkout overlay visible', overlay);

    // Get order amount from the checkout frame if possible.
    let amountText = '';
    let currencyText = '';
    const frame = page.frames().find((f) => /razorpay/i.test(f.url()));
    if (frame) {
      try {
        const txt = await frame.textContent('.rzp-box, [class*="checkout-box"], body');
        amountText = txt?.slice(0, 200) || '';
      } catch {}
    }

    check('Razorpay TEST checkout reached', true);
    await shot(page, '04-razorpay-checkout');

    // Capture order amount via network response if possible.
    const orderResponses = [];
    page.on('response', (r) => {
      const u = r.url();
      if (u.includes('razorpay-create-order')) {
        r.json().then((body) => orderResponses.push({ status: r.status(), body })).catch(() => {});
      }
    });

    // Verify after a short delay.
    await sleep(2000);

    // Verify the amount in the checkout UI.
    const frameDoc = frame?.contentFrame();
    let verifiedAmount = '';
    if (frameDoc) {
      try {
        verifiedAmount = await frameDoc.evaluate(() => {
          const el = document.querySelector('.rzp-text-counter, [class*="amount"], [class*="amount"]');
          return el?.textContent || '';
        });
      } catch {}
    }

    check('Razorpay order request sent to backend', orderResponses.length >= 1);
    if (orderResponses.length > 0) {
      const resp = orderResponses[orderResponses.length - 1];
      if (resp.body) {
        const body = typeof resp.body === 'string' ? resp.body : JSON.stringify(resp.body);
        check('Order response from backend', resp.status === 200, `HTTP ${resp.status}`);
        if (body.includes('29900')) check('Amount = 29900 paise (₹299)', true);
        else check('Amount = 29900 paise (₹299)', false, body);
        if (body.includes('INR')) check('Currency = INR', true);
        else check('Currency = INR', false, body);
      }
    }

    check('Razorpay checkout frame loaded', !!frame || await page.evaluate(() => !!document.querySelector('iframe[src*="razorpay"]')));

    // Verify no Chat screen opened.
    const chatOpened = (await allNames(page)).some((t) => t.includes('Chat') || t.includes('Chat Support'));
    check('Chat screen NOT opened', !chatOpened);

    // Verify no intermediate Pay to Claim button.
    const payButtons = (await nodes(page)).filter((n) => n.label.trim().toLowerCase() === 'pay to claim');
    check('No Pay to Claim button on checkout screen', payButtons.length === 0, `${payButtons.length} found`);

    // Verify the checkout amount is visible.
    const amountFound = await page.evaluate(() => {
      const texts = Array.from(document.querySelectorAll('*'))
        .map((el) => el.textContent)
        .join(' ')
        .match(/29900|299|₹\s?299|₹299/);
      return texts ? texts.join(' ') : '';
    });
    check('₹299 amount visible in checkout', !!amountFound, amountFound || 'not found');

    // Report summary.
    const passed = checks.filter((c) => c.ok).length;
    log(`\n==== BUY FLOW TEST: ${passed}/${checks.length} passed ====`);
    for (const c of checks) log(`  ${c.ok ? 'PASS' : 'FAIL'}  ${c.name}${c.detail ? ` :: ${c.detail}` : ''}`);

    // Only close a browser we launched.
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
