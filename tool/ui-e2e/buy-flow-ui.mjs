// Real-browser acceptance test for the Buy -> Chat -> automatic ZIP Card ->
// "Pay to Claim" flow, driven against the live Flutter Web (debug) build that
// talks to the real Firebase project.
//
// Flutter's modern web renderer paints into a canvas, so there is no DOM text to
// query. We therefore turn on Flutter's accessibility (semantics) overlay, which
// mirrors each widget as a <flt-semantics> element. Flutter exposes the
// accessible NAME either as the element's TEXT CONTENT (plain text/buttons) or,
// for control roles such as tabs, as `aria-label`. Each node also carries an
// on-screen box, so we locate widgets by name and click their centres.
//
// Prerequisites (static debug bundle, so the browser can reload freely):
//   flutter build web --debug --dart-define=ENABLE_SKIP_LOGIN=true
//   node tool/ui-e2e/serve.mjs        # serves build/web on :7357
//
// Run:
//   node tool/ui-e2e/buy-flow-ui.mjs
//
// Env: APP_URL, CHROME_PATH, TARGET_TITLE, HEADLESS=1, PAUSE_PAY=1

import { chromium } from 'playwright-core';
import fs from 'node:fs';
import path from 'node:path';

const APP_URL = process.env.APP_URL || 'http://127.0.0.1:7357';
const CHROME_PATH =
  process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TARGET_TITLE = process.env.TARGET_TITLE || 'Blood Donation';
const HEADLESS = process.env.HEADLESS === '1';
const PAUSE_PAY = process.env.PAUSE_PAY === '1';
// When set (e.g. http://127.0.0.1:52377), attach to an ALREADY-RUNNING Chrome
// over CDP instead of launching a new one. Needed for `flutter run -d chrome`:
// that dev server injects the DWDS hot-reload client, and a *second* browser
// (a fresh Playwright launch) never finishes booting the Flutter view. The tab
// `flutter run` opened is the only one with a working DWDS handshake.
const CDP_URL = process.env.CDP_URL || '';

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
  // Screenshots are evidence only; never let one abort the run. On a
  // CDP-attached page (flutter run's Chrome) a capture can time out when a
  // device-metrics override is active, which would otherwise fail the flow.
  try {
    await page.screenshot({ path: file, timeout: 8000 });
    log(`   [shot] ${file}`);
  } catch (e) {
    log(`   [shot] skipped (${String(e.message).split('\n')[0]})`);
  }
}

/** All named semantics nodes (text content or aria-label), with on-screen boxes. */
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
          // Flutter merges a card's descendants into one group node whose label
          // lands in `aria-label` (e.g. "Title\n&#8377;1,500") while the text
          // content is just the button inside it. Match against both.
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
  let visible = [];
  while (Date.now() < deadline) {
    const ns = await nodes(page);
    const matches = ns.filter(
      (n) =>
        n.label.toLowerCase().includes(substring.toLowerCase()) &&
        (role ? role.includes(n.role) : true),
    );
    if (matches.length) {
      // Prefer leaf nodes (most specific), then the smallest area.
      matches.sort((a, b) => Number(b.leaf) - Number(a.leaf) || a.w * a.h - b.w * b.h);
      return matches[0];
    }
    visible = [...new Set(ns.map((n) => n.label))].slice(0, 40);
    await sleep(400);
  }
  throw new Error(
    `Timed out waiting for "${substring}"${role ? ` [${role}]` : ''}. Visible: ${JSON.stringify(visible)}`,
  );
}

async function clickNode(page, node, label = '') {
  log(`   [click] ${label || node.name} @ (${Math.round(node.cx)},${Math.round(node.cy)})`);
  await page.mouse.move(node.cx, node.cy);
  await sleep(80);
  await page.mouse.click(node.cx, node.cy);
}

/**
 * Waits for Razorpay's Checkout.js modal to appear in the page. Checkout.js
 * injects an iframe; some builds wrap it in a container and/or a shadow root, so
 * all three shapes are checked.
 */
async function waitForRazorpayOverlay(page, timeout = 30000) {
  try {
    await page.waitForFunction(
      () => {
        const sel =
          'iframe[src*="razorpay"], #razorpay-checkout-frame, .razorpay-container';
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

/**
 * Waits until the Flutter app has booted. Accepts EITHER the accessibility
 * placeholder (fresh load) OR an already-populated semantics tree (a reused
 * `flutter run` tab where accessibility was enabled on a previous attach).
 */
async function waitForFlutterBoot(page, timeout = 180000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const state = await page
      .evaluate(() => ({
        placeholder: !!document.querySelector('flt-semantics-placeholder'),
        view: !!document.querySelector('flutter-view, flt-glass-pane'),
        semantics: document.querySelectorAll('flt-semantics').length,
      }))
      .catch(() => ({}));
    if (state.placeholder || state.semantics > 0 || state.view) return true;
    await sleep(500);
  }
  throw new Error('Timed out waiting for the Flutter app to boot');
}

async function enableAccessibility(page) {
  // Semantics may already be on (e.g. a reused `flutter run` tab from a prior
  // attach), in which case the placeholder is gone and the nodes are present.
  if ((await nodes(page)).length > 0) return true;
  await page.waitForSelector('flt-semantics-placeholder', { timeout: 60000 });
  // The placeholder is a 1x1 box off-screen; enlarge and move it so a trusted
  // click can land on it.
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
  let browser;
  let page;
  let reusedTab = false;

  if (CDP_URL) {
    log(`Attaching to a running Chrome over CDP -> ${CDP_URL}`);
    browser = await chromium.connectOverCDP(CDP_URL);
    const context = browser.contexts()[0] || (await browser.newContext());
    const pages = context.pages();
    // Reuse the tab `flutter run` opened if it is already pointed at our app;
    // otherwise take the first tab. A freshly-created tab would be a second
    // DWDS client and would never boot.
    page =
      pages.find((p) => /(?:127\.0\.0\.1|localhost):7357/.test(p.url())) ||
      pages[0] ||
      (await context.newPage());
    reusedTab = true;
    // The window `flutter run` opens is desktop-sized; at that width the
    // collection cards are ~728px tall and their Buy button sits below the
    // fold (clipped out of semantics). Emulate a phone viewport so the whole
    // card — including Buy — is on screen, matching the device the app targets.
    await page.setViewportSize({ width: 500, height: 920 }).catch(() => {});
  } else {
    log(`Launching Chrome (${HEADLESS ? 'headless' : 'headed'}) -> ${APP_URL}`);
    browser = await chromium.launch({
      executablePath: CHROME_PATH,
      headless: HEADLESS,
      args: [
        '--enable-unsafe-swiftshader',
        '--disable-background-timer-throttling',
        '--disable-renderer-backgrounding',
        '--disable-backgrounding-occluded-windows',
        '--no-first-run',
        '--no-default-browser-check',
        '--window-size=520,960',
      ],
    });
    const context = await browser.newContext({
      viewport: { width: 500, height: 920 },
      deviceScaleFactor: 1,
    });
    page = await context.newPage();
  }

  const pageErrors = [];
  page.on('pageerror', (e) => {
    pageErrors.push(String(e.message || e));
    if (!/favicon/i.test(String(e.message))) {
      log(
        '   [pageerror]',
        JSON.stringify({
          name: e.name,
          message: String(e.message || e).slice(0, 160),
          filename: e.filename,
          line: e.lineno,
          stack: String(e.stack || '').split('\n').slice(0, 3).join(' | '),
        }),
      );
    }
  });
  // Surface app/console errors (e.g. a failed anonymous sign-in) so a stalled
  // login is diagnosable rather than just a timeout.
  page.on('console', (m) => {
    if (m.type() === 'error') {
      const loc = m.location();
      log('   [console.error]', `${m.text().slice(0, 160)}${loc?.url ? ` @ ${loc.url}` : ''}`);
    }
  });

  try {
    // Never reload a `flutter run` page: the reload drops the DWDS handshake
    // and the Flutter view never boots again. Instead reuse the tab as-is; it
    // starts on the login screen, which is the state the flow expects.
    if (reusedTab) {
      log(`Reusing the booted tab at ${page.url()}`);
    } else {
      await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 180000 });
    }
    log('Waiting for Flutter Web to boot...');
    await waitForFlutterBoot(page, 180000);
    await sleep(4000);

    const a11y = await enableAccessibility(page);
    check('Flutter accessibility (semantics) overlay enabled', a11y);
    await shot(page, '01-login');
    check(
      'Login screen rendered (title present)',
      (await allNames(page)).some((t) => t.includes('Student Project App')),
    );

    // ---- Login via the DEV-only Skip login (anonymous) button -------------
    const skip = await waitNamed(page, 'Skip login', { role: ['button'], timeout: 45000 });
    check('"Skip login" DEV button is rendered', !!skip);

    // The first anonymous sign-in on a cold bundle can be slow, so retry the
    // tap rather than failing the whole run on a single lost click.
    let collectionTab = null;
    for (let attempt = 1; attempt <= 3 && !collectionTab; attempt++) {
      const target = attempt === 1
        ? skip
        : await waitNamed(page, 'Skip login', { role: ['button'], timeout: 10000 }).catch(() => null);
      if (!target) break;
      await clickNode(page, target, attempt === 1 ? 'Skip login' : `Skip login (retry ${attempt})`);
      collectionTab = await waitNamed(page, 'Collection', { role: ['tab'], timeout: 30000 }).catch(
        () => null,
      );
    }
    check('Signed in; reached the home shell (Collection tab present)', !!collectionTab);
    if (!collectionTab) throw new Error('login did not reach the home shell');
    await shot(page, '02-home');

    // ---- Collection: find the target card's Buy button --------------------
    await clickNode(page, collectionTab, 'Collection tab');
    const titleNode = await waitNamed(page, TARGET_TITLE, { timeout: 45000 });
    check(`Collection lists a project matching "${TARGET_TITLE}"`, !!titleNode, titleNode.name);

    const ns = await nodes(page);
    const buyNodes = ns.filter((n) => n.role === 'button' && n.label.trim().toLowerCase() === 'buy');
    check('Buy button(s) rendered on project cards', buyNodes.length > 0, `${buyNodes.length} found`);
    buyNodes.sort(
      (a, b) =>
        Math.hypot(a.cx - titleNode.cx, a.cy - titleNode.cy) -
        Math.hypot(b.cx - titleNode.cx, b.cy - titleNode.cy),
    );
    const buy = buyNodes[0];
    await shot(page, '03-collection');
    await clickNode(page, buy, `Buy for "${titleNode.name}"`);

    // ---- Chat: wait for the automatic ZIP card + Pay to Claim -------------
    log('Waiting for the automatic ZIP card...');
    const auto = await waitNamed(page, 'Admin', { timeout: 45000 });
    check('Admin card is rendered', !!auto);

    const pay = await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
    check('"Pay to Claim" action is rendered', !!pay);
    await shot(page, '04-zip-card');

    const chatNames = await allNames(page);
    check(
      'ZIP card names the correct project',
      chatNames.some((t) => t.includes(TARGET_TITLE)),
      chatNames.find((t) => t.includes(TARGET_TITLE)) || 'title not present in chat semantics',
    );
    check(
      'Chat no longer shows a stray Buy button',
      !(await nodes(page)).some((n) => n.role === 'button' && n.label.trim().toLowerCase() === 'buy'),
    );

    // ---- Pay to Claim: the button must start a REAL TEST checkout ----------
    if (!PAUSE_PAY) {
      // Capture the backend's create-order response so we can prove the click
      // reached the server (and not just the local UI).
      const orderStatuses = [];
      page.on('response', (r) => {
        if (r.url().includes('razorpay-create-order')) orderStatuses.push(r.status());
      });

      await clickNode(page, pay, 'Pay to Claim');

      // On web the sheet is Razorpay's Checkout.js modal; razorpay_flutter has
      // no web platform, so this is the step that used to throw.
      const overlay = await waitForRazorpayOverlay(page, 30000);
      await sleep(1500);
      await shot(page, '05-after-pay');

      const orderStatus = orderStatuses.length
        ? orderStatuses[orderStatuses.length - 1]
        : null;
      check(
        'Pay to Claim requested a TEST order from the backend',
        orderStatus === 200,
        `razorpay-create-order status=${orderStatus}`,
      );
      check('Razorpay checkout opened in the browser', overlay);
      check(
        'Pay to Claim raised no unhandled error',
        pageErrors.length === 0,
        `pageErrors=${pageErrors.length}`,
      );
      log(`   [pay] order=${orderStatus} overlay=${overlay} pageErrors=${pageErrors.length}`);
    }
  } catch (err) {
    check('Flow completed without throwing', false, String(err?.message || err));
    try {
      await shot(page, '99-failure');
      log('   [visible names]', JSON.stringify(await allNames(page)));
    } catch {
      /* ignore */
    }
  } finally {
    const passed = checks.filter((c) => c.ok).length;
    log(`\n==== UI CHECKS: ${passed}/${checks.length} passed ====`);
    for (const c of checks) log(`  ${c.ok ? 'PASS' : 'FAIL'}  ${c.name}${c.detail ? ` :: ${c.detail}` : ''}`);
    // Only close a browser we launched; a CDP-attached Chrome belongs to
    // `flutter run` and must be left alone.
    if (!CDP_URL) await browser.close().catch(() => {});
    process.exit(passed === checks.length ? 0 : 1);
  }
}

main().catch((e) => {
  console.error('FATAL', e);
  process.exit(2);
});
