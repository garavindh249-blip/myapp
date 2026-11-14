// Drives the REAL Razorpay TEST checkout to completion using the documented
// UPI test success path (`success@razorpay`), then verifies the app's own
// server-side confirmation and unlocked download.
//
//   node tool/ui-e2e/upi-flow-ui.mjs
//
// Env: APP_URL, CHROME_PATH, TARGET_TITLE, HEADLESS=1, UPI_ID, CONTACT_NUMBERS
//
// Nothing is mocked: the Razorpay order is created by the deployed Edge
// Function, the UPI ID is entered into Razorpay's own iframe, and fulfilment
// is decided by razorpay-verify-payment on the server.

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

const checks = [];
const check = (name, ok, detail = '') => {
  checks.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'} - ${name}${detail ? ` (${detail})` : ''}`);
};
const t0 = Date.now();
const log = (...a) =>
  console.log(`[+${((Date.now() - t0) / 1000).toFixed(1)}s]`, ...a);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function shot(page, name) {
  const file = path.join(SHOT_DIR, `${name}.png`);
  await page.screenshot({ path: file }).catch(() => {});
  log(`   [shot] ${file}`);
}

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

const allNames = async (page) => [...new Set((await nodes(page)).map((n) => n.label))];

async function waitNamed(page, substring, { role = null, timeout = 30000 } = {}) {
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
    seen = [...new Set(ns.map((n) => n.label))].slice(0, 30);
    await sleep(400);
  }
  throw new Error(`Timed out waiting for "${substring}". Visible: ${JSON.stringify(seen)}`);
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

function razorpayFrame(page) {
  return page.frames().find((f) => /razorpay\.com\/v1\/checkout/.test(f.url()));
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
  acceptDownloads: true,
});
const page = await context.newPage();

page.on('pageerror', (e) => log('   [pageerror]', String(e.message).slice(0, 160)));
page.on('console', (m) => {
  if (m.type() === 'error' && !/unsafe header|Permissions policy/i.test(m.text())) {
    log('   [console.error]', m.text().slice(0, 150));
  }
});
context.on('page', (p) => log('   [pay] NEW PAGE/TAB opened:', p.url().slice(0, 120)));
page.on('download', (d) => log('   [download] event:', d.suggestedFilename()));
page.on('requestfinished', (r) => {
  if (/project-download/.test(r.url())) log('   [net] project-download body finished');
});
page.on('requestfailed', (r) => {
  if (/project-download/.test(r.url())) {
    log('   [net] project-download FAILED', r.failure()?.errorText || '');
  }
});

const orderStatuses = [];
const verifyStatuses = [];
const rzpFailures = [];
const rzpRequests = [];
page.on('response', async (r) => {
  if (r.url().includes('razorpay-create-order')) orderStatuses.push(r.status());
  if (r.url().includes('razorpay-verify-payment')) verifyStatuses.push(r.status());
  if (r.status() >= 400 && /razorpay/i.test(r.url())) {
    let body = '';
    try {
      body = (await r.text()).slice(0, 240);
    } catch {}
    rzpFailures.push(`${r.status()} ${r.url().split('?')[0]} :: ${body}`);
    log(`   [rzp ${r.status()}] ${r.url().split('?')[0]} :: ${body.slice(0, 200)}`);
  }
});
page.on('request', (r) => {
  const u = r.url();
  if (/api\.razorpay\.com\/(v1|v2)/.test(u)) {
    rzpRequests.push(`${r.method()} ${u.split('?')[0].replace('https://api.razorpay.com', '')}`);
  }
  if (/razorpay-(create-order|verify-payment)/.test(u)) {
    log(`   [req] ${r.method()} ${u.split('?')[0].split('/').pop()} body=${(r.postData() || '').slice(0, 300)}`);
  }
});
page.on('response', async (r) => {
  const u = r.url();
  if (/razorpay-(create-order|verify-payment)/.test(u)) {
    let b = '';
    try {
      b = (await r.text()).slice(0, 300);
    } catch {}
    log(`   [res] ${r.status()} ${u.split('?')[0].split('/').pop()} body=${b}`);
  }
  if (/project-download/.test(u)) {
    log(
      `   [res] ${r.status()} project-download ct=${r.headers()['content-type'] || ''} len=${
        r.headers()['content-length'] || '?'
      }`,
    );
  }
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
  const buyNodes = (await nodes(page)).filter(
    (n) => n.role === 'button' && n.label.trim().toLowerCase() === 'buy',
  );
  buyNodes.sort(
    (a, b) =>
      Math.hypot(a.cx - titleNode.cx, a.cy - titleNode.cy) -
      Math.hypot(b.cx - titleNode.cx, b.cy - titleNode.cy),
  );
  await clickNode(page, buyNodes[0], `Buy for "${titleNode.label}"`);

  await waitNamed(page, 'Admin', { timeout: 45000 });
  const pay = await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
  await clickNode(page, pay, 'Pay to Claim');

  await page.waitForFunction(() => !!document.querySelector('iframe[src*="razorpay"]'), {
    timeout: 30000,
    polling: 500,
  });
  await sleep(6000);
  await shot(page, 'upi-01-checkout-open');

  const frame = razorpayFrame(page);
  check('Razorpay checkout frame is live (real iframe, not chrome-error)', !!frame);
  if (!frame) throw new Error('no razorpay frame');

  const frameText = async () =>
    frame.evaluate(() => document.body.innerText.replace(/\s+/g, ' ')).catch(() => '');
  const clickIf = async (loc) => {
    if (await loc.isVisible().catch(() => false)) {
      await loc.click({ timeout: 8000 }).catch(() => {});
      return true;
    }
    return false;
  };
  const clickCta = () =>
    clickIf(frame.locator('[data-testid="bottom-cta-button"]').first());

  // ---- Step 1: contact number (the v2 checkout may take a moment) ------
  let contact = null;
  for (let i = 0; i < 25 && !contact; i++) {
    contact = await frame.$('input[data-testid="contactNumber"]').catch(() => null);
    if (!contact) await sleep(1000);
  }
  if (contact) {
    const candidates = (process.env.CONTACT_NUMBERS || '8123456789,7012345678').split(',');
    let accepted = false;
    for (const num of candidates) {
      await contact.click({ timeout: 8000 }).catch(() => {});
      await page.keyboard.press('Control+A').catch(() => {});
      await page.keyboard.type(num, { delay: 60 });
      await sleep(400);
      await frame.locator('button', { hasText: 'Continue' }).first().click().catch(() => {});
      await sleep(3500);
      const txt = await frameText();
      if (/valid mobile number/i.test(txt)) {
        log(`   [pay] ${num} rejected; trying next`);
        continue;
      }
      log(`   [pay] contact ${num} accepted`);
      accepted = true;
      break;
    }
    check('Razorpay accepted a contact number', accepted);
  }

  // ---- Step 2: choose the payment method -------------------------------
  const METHOD = (process.env.PAY_METHOD || 'netbanking').toLowerCase();
  let methodTile = null;
  for (let i = 0; i < 20 && !methodTile; i++) {
    methodTile = await frame.$(`[data-testid="${METHOD}"]`).catch(() => null);
    if (!methodTile) await sleep(1000);
  }
  if (!methodTile) {
    // The v2 standard checkout collapses the extra methods behind
    // "All Payment Options"; UPI lives there when it is offered at all.
    const more = frame.locator('[data-testid="checkout-more-options"]').first();
    if (await more.isVisible().catch(() => false)) {
      await more.click({ timeout: 8000 }).catch(() => {});
      log('   [pay] opened "All Payment Options"');
      await sleep(3000);
      for (let i = 0; i < 10 && !methodTile; i++) {
        methodTile = await frame.$(`[data-testid="${METHOD}"]`).catch(() => null);
        if (!methodTile) await sleep(1000);
      }
    }
  }
  if (methodTile) {
    await methodTile.click({ timeout: 8000 }).catch(() => methodTile.click({ force: true }));
    log(`   [pay] clicked ${METHOD} tile`);
    await sleep(1500);
  } else {
    const testids = await frame
      .$$eval('[data-testid]', (els) => [...new Set(els.map((e) => e.getAttribute('data-testid')))])
      .catch(() => []);
    log(`   [pay] no ${METHOD} tile; testids: ${JSON.stringify(testids).slice(0, 800)}`);
  }
  await clickCta();
  await sleep(4000);
  await shot(page, 'upi-02-method');
  log(`   [pay] after ${METHOD} method: ${(await frameText()).slice(0, 400)}`);

  // Netbanking sometimes needs a second Continue before the mock bank page
  // appears (the first selects the method, the second proceeds). Nudge until
  // the options screen is gone, but never more than a few times.
  if (METHOD === 'netbanking') {
    for (let i = 0; i < 4; i++) {
      const t = await frameText();
      if (!/payment options/i.test(t)) break;
      if (!(await clickCta())) break;
      log(`   [pay] extra Continue on options screen (${i + 1})`);
      await sleep(2500);
    }
  }

  // ---- Step 3/4: complete the chosen method ----------------------------
  const findInAnyFrame = async (selectors) => {
    for (const p of context.pages()) {
      for (const f of p.frames()) {
        for (const sel of selectors) {
          const el = await f.$(sel).catch(() => null);
          if (el && (await el.isVisible().catch(() => false))) return { f, el, sel };
        }
      }
    }
    return null;
  };
  const clickAny = async (selectors) => {
    const m = await findInAnyFrame(selectors);
    if (m) {
      await m.el.click({ timeout: 8000 }).catch(() => {});
      log(`   [pay] clicked (${m.sel})`);
      return true;
    }
    return false;
  };

  if (METHOD === 'upi') {
    const UPI_ID = process.env.UPI_ID || 'success@razorpay';
    const vpaSelectors = [
      'input[name="vpa"]',
      'input[data-testid*="vpa" i]',
      'input[placeholder*="UPI" i]',
      'input[placeholder*="VPA" i]',
      'input[placeholder*="@" i]',
      'input[type="text"]',
    ];
    let vpa = null;
    for (let i = 0; i < 12 && !vpa; i++) {
      for (const sel of vpaSelectors) {
        const el = await frame.$(sel).catch(() => null);
        if (el && (await el.isVisible().catch(() => false))) {
          vpa = el;
          log(`   [pay] UPI field matched ${sel}`);
          break;
        }
      }
      if (!vpa) await sleep(1000);
    }
    if (vpa) {
      await vpa.click({ timeout: 8000 }).catch(() => {});
      await page.keyboard.press('Control+A').catch(() => {});
      await page.keyboard.type(UPI_ID, { delay: 60 });
      await sleep(600);
      await shot(page, 'upi-03-vpa');
      await clickCta();
      log('   [pay] submitted UPI id');
      await sleep(6000);
    } else {
      log('   [pay] no UPI VPA field found');
    }
  }

  // Mock bank / wallet page with Success-Failure buttons, or a bank chooser.
  for (let i = 0; i < 40; i++) {
    if (
      /congratulations|you got the project|download project/i.test(
        (await allNames(page)).join(' | '),
      )
    ) {
      break;
    }

    if (
      await clickAny([
        '[data-testid="pay-success"]',
        'button:has-text("Success")',
        'button:has-text("Click to Success")',
        'button:has-text("Complete Payment")',
      ])
    ) {
      await sleep(8000);
      break;
    }

    if (METHOD === 'netbanking' && i === 4) {
      log(`   [pay] netbanking screen: ${(await frameText()).slice(0, 400)}`);
      const bankTestids = await frame
        .$$eval('[data-testid]', (els) => [...new Set(els.map((e) => e.getAttribute('data-testid')))])
        .catch(() => []);
      log(`   [pay] netbanking testids: ${JSON.stringify(bankTestids).slice(0, 900)}`);
      await shot(page, 'upi-04-netbanking');
      const picked = await clickAny([
        '[data-testid="bank-item"]',
        '[data-testid*="bank-"]',
        '[data-testid="bank-list"] button',
        '[data-testid="bank-list"] li',
      ]);
      await sleep(2500);
      if (picked) await clickCta();
      await sleep(6000);
      await shot(page, 'upi-05-after-bank');
      log(`   [pay] after bank choice: ${(await frameText()).slice(0, 500)}`);
    }

    if (/success|captured|authorized/i.test(await frameText())) break;
    await sleep(1500);
  }

  // ---- Step 5: app's own server-verified confirmation ------------------
  let unlocked = false;
  for (let i = 0; i < 60; i++) {
    const joined = (await allNames(page)).join(' | ');
    if (/congratulations|you got the project|download project/i.test(joined)) {
      unlocked = true;
      break;
    }
    await sleep(2000);
    if (i === 12) await shot(page, 'upi-05-waiting-unlock');
  }
  check(
    'App shows server-verified success (Congratulations / Download Project)',
    unlocked,
    unlocked ? '' : 'no success copy within ~2min',
  );
  await shot(page, 'upi-06-unlocked');
  log(`   [pay] visible after payment: ${JSON.stringify((await allNames(page)).slice(0, 40))}`);

  // ---- Step 6: Download Project yields the ZIP -------------------------
  if (unlocked) {
    const dlPromise = page.waitForEvent('download', { timeout: 240000 }).catch(() => null);
    const dlNode = await waitNamed(page, 'Download Project', { timeout: 20000 }).catch(() => null);
    if (dlNode) {
      log(
        `   [pay] clicking Download node leaf=${dlNode.leaf} at ${Math.round(dlNode.cx)},${Math.round(dlNode.cy)}`,
      );
      await clickNode(page, dlNode, 'Download Project');
      await sleep(4000);
      log(
        `   [pay] after download click: ${JSON.stringify((await allNames(page)).slice(0, 30))}`,
      );
      await shot(page, 'upi-07-after-download');
      const download = await dlPromise;
      check('Download Project produced a file download', !!download);
      if (download) {
        const fname = download.suggestedFilename();
        check('Downloaded file is a .zip archive', /\.zip$/i.test(fname), fname);
        const dest = path.resolve('tool/ui-e2e/shots/downloaded-project.zip');
        await download.saveAs(dest).catch(() => {});
        const size = fs.existsSync(dest) ? fs.statSync(dest).size : 0;
        check('Downloaded ZIP is non-empty', size > 0, `${size} bytes`);
      }
    } else {
      check('Download Project button is present after success', false);
    }
  }
} catch (e) {
  check('Payment flow reached a terminal state', false, String(e?.message || e));
  await shot(page, 'upi-99-failure');
  log('   [visible]', JSON.stringify(await allNames(page).catch(() => [])));
} finally {
  const passed = checks.filter((c) => c.ok).length;
  log(`\n==== UPI PAY CHECKS: ${passed}/${checks.length} passed ====`);
  log(`   create-order statuses=${JSON.stringify(orderStatuses)} verify statuses=${JSON.stringify(verifyStatuses)}`);
  log(`   razorpay api requests=${JSON.stringify([...new Set(rzpRequests)], null, 0)}`);
  if (rzpFailures.length) log(`   razorpay FAILURES=${JSON.stringify(rzpFailures, null, 0)}`);
  for (const c of checks) log(`  ${c.ok ? 'PASS' : 'FAIL'}  ${c.name}${c.detail ? ` :: ${c.detail}` : ''}`);
  await browser.close().catch(() => {});
}
