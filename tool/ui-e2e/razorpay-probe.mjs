// Exploratory probe: reach the Razorpay TEST checkout and dump the iframe DOM
// so the payment automation can target real selectors. Not a test.
//
//   node tool/ui-e2e/razorpay-probe.mjs
//
// Env: APP_URL, CHROME_PATH, TARGET_TITLE, HEADLESS=1

import { chromium } from 'playwright-core';
import fs from 'node:fs';
import path from 'node:path';

const APP_URL = process.env.APP_URL || 'http://127.0.0.1:7357';
const CHROME_PATH =
  process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TARGET_TITLE = process.env.TARGET_TITLE || 'Blood Donation';
const HEADLESS = process.env.HEADLESS === '1';

const SHOT_DIR = path.resolve('tool/ui-e2e/shots');
fs.mkdirSync(SHOT_DIR, { recursive: true });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const log = (...a) => console.log(...a);

async function nodes(page) {
  return page.$$eval('flt-semantics', (els) =>
    els
      .map((e) => {
        const r = e.getBoundingClientRect();
        const text = (e.textContent || '').trim();
        const aria = (e.getAttribute('aria-label') || '').trim();
        return {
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

async function waitNamed(page, substring, { role = null, timeout = 30000 } = {}) {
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
    await sleep(400);
  }
  throw new Error(`Timed out waiting for "${substring}"`);
}

async function clickNode(page, node, label = '') {
  log(`   [click] ${label || node.label}`);
  await page.mouse.move(node.cx, node.cy);
  await sleep(80);
  await page.mouse.click(node.cx, node.cy);
}

async function enableAccessibility(page) {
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

const browser = await chromium.launch({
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
const page = await context.newPage();
page.on('pageerror', (e) => log('   [pageerror]', String(e.message).slice(0, 200)));
page.on('console', (m) => {
  if (m.type() === 'error') log('   [console.error]', m.text().slice(0, 200));
});
page.on('requestfailed', (r) =>
  log('   [requestfailed]', r.url().slice(0, 160), r.failure()?.errorText),
);
page.on('response', (r) => {
  if (/razorpay/i.test(r.url())) log('   [response]', r.status(), r.url().slice(0, 160));
});

try {
  await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 180000 });
  await page.waitForSelector('flt-semantics-placeholder', { timeout: 180000 });
  await sleep(4000);
  await enableAccessibility(page);

  const skip = await waitNamed(page, 'Skip login', { role: ['button'], timeout: 45000 });
  await clickNode(page, skip, 'Skip login');
  const collectionTab = await waitNamed(page, 'Collection', { role: ['tab'], timeout: 30000 });
  await clickNode(page, collectionTab, 'Collection');

  const titleNode = await waitNamed(page, TARGET_TITLE, { timeout: 45000 });
  const ns = await nodes(page);
  const buyNodes = ns.filter((n) => n.role === 'button' && n.label.trim().toLowerCase() === 'buy');
  buyNodes.sort(
    (a, b) =>
      Math.hypot(a.cx - titleNode.cx, a.cy - titleNode.cy) -
      Math.hypot(b.cx - titleNode.cx, b.cy - titleNode.cy),
  );
  await clickNode(page, buyNodes[0], `Buy for "${titleNode.label}"`);

  await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
  const pay = await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
  await clickNode(page, pay, 'Pay to Claim');

  // Wait for the Razorpay iframe/container.
  await page.waitForFunction(
    () => !!document.querySelector('iframe[src*="razorpay"], #razorpay-checkout-frame, .razorpay-container'),
    { timeout: 30000, polling: 500 },
  );
  await sleep(6000);

  await page.screenshot({ path: path.join(SHOT_DIR, 'probe-00-checkout.png') });

  const iframeInfo = await page.evaluate(() =>
    Array.from(document.querySelectorAll('iframe')).map((f) => ({
      src: f.getAttribute('src'),
      id: f.id,
      cls: f.className,
      w: f.getBoundingClientRect().width,
      h: f.getBoundingClientRect().height,
    })),
  );
  log('\n=== iframe elements ===', JSON.stringify(iframeInfo, null, 1));

  const frames = page.frames();
  log(`\n=== ${frames.length} frames ===`);
  for (const f of frames) {
    log(`  frame: ${f.url()}`);
  }

  const rzp = frames.filter((f) => /razorpay/i.test(f.url()));
  log(`\n=== ${rzp.length} razorpay frames ===`);
  for (const f of rzp) {
    log(`\n----- frame ${f.url()} -----`);
    try {
      const html = await f.evaluate(() => document.body ? document.body.innerHTML : '');
      log(html.slice(0, 12000));
    } catch (e) {
      log('  (cannot evaluate)', String(e.message));
    }
    try {
      const controls = await f.evaluate(() => {
        const out = [];
        for (const el of Array.from(document.querySelectorAll('input,button,a,select,[role=button]'))) {
          out.push({
            tag: el.tagName.toLowerCase(),
            type: el.getAttribute('type'),
            name: el.getAttribute('name'),
            id: el.id,
            cls: (el.className || '').toString().slice(0, 80),
            text: (el.textContent || '').trim().slice(0, 60),
            placeholder: el.getAttribute('placeholder'),
            aria: el.getAttribute('aria-label'),
            data: el.getAttributeNames().filter((a) => a.startsWith('data-')).slice(0, 6),
          });
        }
        return out;
      });
      log('\n  CONTROLS:', JSON.stringify(controls, null, 1).slice(0, 8000));
    } catch (e) {
      log('  (cannot list controls)', String(e.message));
    }
  }

  await sleep(3000);
} catch (e) {
  log('PROBE ERROR', String(e?.message || e));
  await page.screenshot({ path: path.join(SHOT_DIR, 'probe-error.png') }).catch(() => {});
} finally {
  await browser.close().catch(() => {});
}
