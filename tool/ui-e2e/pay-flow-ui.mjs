// Drives the REAL Razorpay TEST checkout to completion inside Checkout.js, then
// verifies the app's own server-side confirmation and unlocked download.
//
//   node tool/ui-e2e/pay-flow-ui.mjs
//
// Env: APP_URL, CHROME_PATH, TARGET_TITLE, HEADLESS=1, PAUSE_PAY=1
//
// Nothing is mocked: the Razorpay order is created by the deployed Edge
// Function, the card is entered into Razorpay's own iframe, and fulfilment is
// decided by razorpay-verify-payment on the server.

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
const log = (...a) => console.log(...a);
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

/** The Razorpay checkout frame, if present. */
function razorpayFrame(page) {
  return page.frames().find((f) => /razorpay\.com\/v1\/checkout/.test(f.url()));
}

/** Compact list of interactive controls in a frame. */
async function controls(frame) {
  return frame.evaluate(() => {
    const out = [];
    for (const el of Array.from(
      document.querySelectorAll('input,button,[role=button],a[data-testid]'),
    )) {
      const r = el.getBoundingClientRect();
      if (r.width === 0 && r.height === 0) continue;
      out.push({
        tag: el.tagName.toLowerCase(),
        testid: el.getAttribute('data-testid'),
        type: el.getAttribute('type'),
        name: el.getAttribute('name'),
        placeholder: el.getAttribute('placeholder'),
        text: (el.textContent || '').trim().slice(0, 40),
        visible: r.width > 0 || r.height > 0,
      });
    }
    return out;
  });
}

async function dumpControls(frame, tag) {
  try {
    log(`   [controls:${tag}] ${JSON.stringify(await controls(frame))}`);
  } catch (e) {
    log(`   [controls:${tag}] <frame gone> ${String(e.message).slice(0, 80)}`);
  }
}

/** Click the first element in `frame` matching a testid or a visible text. */
async function clickIn(frame, { testid, text, contains }) {
  const sel = testid ? `[data-testid="${testid}"]` : null;
  const handle = sel ? await frame.$(sel) : null;
  if (handle) {
    await handle.click({ timeout: 8000 }).catch(() => handle.click({ force: true }));
    return true;
  }
  const loc = frame.locator(contains ? `text=${contains}` : `text=${text}`);
  const count = await loc.count();
  for (let i = 0; i < count; i++) {
    const el = loc.nth(i);
    if (await el.isVisible().catch(() => false)) {
      await el.click({ timeout: 8000 }).catch(() => el.click({ force: true }));
      return true;
    }
  }
  return false;
}

async function fillIn(frame, selector, value) {
  const el = await frame.$(selector);
  if (!el) return false;
  await el.click({ timeout: 8000 }).catch(() => {});
  await el.fill(value, { timeout: 8000 }).catch(async () => {
    // Some fields (e.g. card number) are not native inputs; type instead.
    await el.click({ force: true }).catch(() => {});
    await frame.page().keyboard.type(value, { delay: 40 });
  });
  return true;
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

const pageErrors = [];
page.on('pageerror', (e) => {
  const msg = String(e.message || e);
  pageErrors.push(msg);
  log('   [pageerror]', msg.slice(0, 180));
});
page.on('console', (m) => {
  if (m.type() === 'error' && !/unsafe header|Permissions policy/i.test(m.text())) {
    log('   [console.error]', m.text().slice(0, 160));
  }
});
context.on('page', (p) => {
  log('   [pay] NEW PAGE/TAB opened:', p.url().slice(0, 120));
  p.on('console', (m) => log('   [tab console]', m.type(), m.text().slice(0, 140)));
});
const rzpFailures = [];
page.on('response', async (r) => {
  if (r.status() >= 400 && /razorpay/i.test(r.url())) {
    let body = '';
    try {
      body = (await r.text()).slice(0, 300);
    } catch {}
    rzpFailures.push(`${r.status()} ${r.url().split('?')[0]} :: ${body}`);
    log(`   [rzp ${r.status()}] ${r.url().split('?')[0]} :: ${body.slice(0, 200)}`);
  }
});

const orderStatuses = [];
const verifyStatuses = [];
const rzpRequests = [];
page.on('response', (r) => {
  if (r.url().includes('razorpay-create-order')) orderStatuses.push(r.status());
  if (r.url().includes('razorpay-verify-payment')) verifyStatuses.push(r.status());
});
page.on('request', (r) => {
  const u = r.url();
  if (/api\.razorpay\.com\/(v1|v2)/.test(u)) {
    rzpRequests.push(`${r.method()} ${u.split('?')[0].replace('https://api.razorpay.com', '')}`);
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
  await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
  const pay = await waitNamed(page, 'Pay to Claim', { role: ['button'], timeout: 45000 });
  await clickNode(page, pay, 'Pay to Claim');

  if (process.env.PAUSE_PAY === '1') {
    log('PAUSE_PAY set; leaving checkout open for 5 minutes.');
    await sleep(300000);
    throw new Error('PAUSE_PAY: stopped before automation');
  }

  await page.waitForFunction(
    () => !!document.querySelector('iframe[src*="razorpay"]'),
    { timeout: 30000, polling: 500 },
  );
  await sleep(6000);
  await shot(page, 'pay-01-checkout-open');

  const frame = razorpayFrame(page);
  check('Razorpay checkout frame is live (real iframe, not chrome-error)', !!frame);
  if (!frame) throw new Error('no razorpay frame');

  // The v2 checkout opens with a contact step.
  await dumpControls(frame, 'open');

  const contact = await frame.$('input[data-testid="contactNumber"]');
  if (contact) {
    await contact.scrollIntoViewIfNeeded().catch(() => {});
    await contact.click({ timeout: 8000 }).catch(() => {});

    const candidates = (process.env.CONTACT_NUMBERS || '9876543210,8123456789,7012345678')
      .split(',');
    let accepted = false;
    for (const num of candidates) {
      await contact.click({ timeout: 8000 }).catch(() => {});
      await page.keyboard.press('Control+A').catch(() => {});
      await page.keyboard.type(num, { delay: 60 });
      await sleep(400);
      const cont = frame.locator('button', { hasText: 'Continue' }).first();
      await cont.click({ timeout: 8000 }).catch(() => {});
      await sleep(3000);
      const txt = await frame
        .evaluate(() => document.body.innerText.replace(/\s+/g, ' '))
        .catch(() => '');
      if (/valid mobile number/i.test(txt)) {
        log(`   [pay] ${num} rejected; trying next`);
        continue;
      }
      log(`   [pay] contact ${num} accepted`);
      accepted = true;
      break;
    }
    check('Razorpay accepted a contact number', accepted);

    await sleep(2500);
    await shot(page, 'pay-02-after-contact');
    await dumpControls(frame, 'after-contact');
    try {
      const txt = await frame.evaluate(() => document.body.innerText.replace(/\s+/g, ' ').slice(0, 1500));
      log(`   [pay] frame text after Continue: ${txt}`);
    } catch (e) {
      log('   [pay] cannot read frame text', String(e.message).slice(0, 80));
    }
    log(`   [pay] frames now: ${JSON.stringify(page.frames().map((f) => f.url().slice(0, 70)))}`);

    // ---- Step 2: choose the Cards method ---------------------------------
    const cardTile = await frame.$('[data-testid="card"]');
    if (cardTile) {
      await cardTile.click({ timeout: 8000 }).catch(() => cardTile.click({ force: true }));
      log('   [pay] clicked Cards tile');
      await sleep(1500);
    } else {
      log('   [pay] no Cards tile found');
    }
    const cta = frame.locator('[data-testid="bottom-cta-button"]').first();
    if (await cta.isVisible().catch(() => false)) {
      await cta.click({ timeout: 8000 }).catch(() => {});
      log('   [pay] clicked bottom CTA Continue');
    }
    await sleep(3500);
    await shot(page, 'pay-03-after-method');
    await dumpControls(frame, 'after-method');
    try {
      const txt = await frame.evaluate(() => document.body.innerText.replace(/\s+/g, ' ').slice(0, 1500));
      log(`   [pay] frame text after method: ${txt}`);
    } catch (e) {
      log('   [pay] cannot read frame text', String(e.message).slice(0, 80));
    }

    // ---- Step 3: Razorpay's documented TEST card -------------------------
    const CARD = process.env.TEST_CARD || '5267318187975449';
    const EXP = process.env.TEST_EXPIRY || '1234';
    const CVV = process.env.TEST_CVV || '123';
    const CARD_NAME = process.env.TEST_CARD_NAME || 'Test Student';
    const EMAIL = process.env.TEST_EMAIL || 'test.student@example.com';

    const field = async (name, value, placeholder = null) => {
      let el = await frame.$(`input[name="${name}"]`);
      if (!el && placeholder) el = await frame.$(`input[placeholder="${placeholder}"]`);
      if (!el) return false;
      await el.scrollIntoViewIfNeeded().catch(() => {});
      await el.click({ timeout: 8000 }).catch(() => {});
      await page.keyboard.press('Control+A').catch(() => {});
      await page.keyboard.type(value, { delay: 70 });
      return true;
    };
    const frameText = async () =>
      frame.evaluate(() => document.body.innerText.replace(/\s+/g, ' ')).catch(() => '');
    const clickCta = async () => {
      const b = frame.locator('[data-testid="bottom-cta-button"]').first();
      if (await b.isVisible().catch(() => false)) {
        await b.click({ timeout: 8000 }).catch(() => {});
        return true;
      }
      return false;
    };
    // Razorpay interrupts card submission with a "save your card?" consent
    // modal; declining it lets the payment continue.
    const dismissSaveCard = async () => {
      for (let i = 0; i < 3; i++) {
        const txt = await frameText();
        if (!/save your card/i.test(txt)) return i > 0;
        const maybe = frame
          .locator('button, [role="button"]', { hasText: /maybe later/i })
          .first();
        if (await maybe.isVisible().catch(() => false)) {
          await maybe.click({ timeout: 8000 }).catch(() => {});
          log('   [pay] dismissed save-card prompt (Maybe later)');
          await sleep(2500);
        } else {
          log('   [pay] save-card prompt shown but no "Maybe later" button found');
          return false;
        }
      }
      return true;
    };

    // The checkout reveals extra required fields (name on card, email) only
    // after the first submit, and interrupts with a "save your card?" consent.
    // Try domestic test cards in turn (the account rejects international IINs)
    // and stop at the first card Razorpay accepts.
    const CARDS = (process.env.TEST_CARDS || CARD).split(',').filter(Boolean);

    let cardSubmitted = false;
    let usedCard = null;
    cards:
    for (const card of CARDS) {
      for (let attempt = 0; attempt < 3; attempt++) {
        await field('card.number', card);
        await field('card.expiry', EXP);
        await field('card.cvv', CVV);
        await field('card.name', CARD_NAME);
        await field('email', EMAIL, 'Enter Email');
        await sleep(600);
        await shot(page, `pay-04-card-${attempt}`);
        await clickCta();
        log(`   [pay] submitted card ${card} (attempt ${attempt + 1})`);
        await sleep(4000);
        await dismissSaveCard();
        await sleep(5000);
        await dismissSaveCard();
        await sleep(3000);
        await shot(page, `pay-05-after-card-${attempt}`);
        await dumpControls(frame, `after-card-${attempt}`);
        const txt = await frameText();
        log(`   [pay] frame text after card submit: ${txt.slice(0, 500)}`);
        const intl =
          /international cards are not supported/i.test(txt) ||
          rzpFailures.some((f) => /international cards are not supported/i.test(f));
        if (intl) {
          log(`   [pay] card ${card} rejected as international; trying next`);
          continue cards;
        }
        if (
          /please enter a valid card number|please fill out this field|enter name on your card|valid expiry|valid cvv/i.test(
            txt,
          )
        ) {
          log('   [pay] form still needs fields; retrying');
          continue;
        }
        cardSubmitted = true;
        usedCard = card;
        break cards;
      }
    }
    check(
      'Card details accepted by Razorpay',
      cardSubmitted,
      usedCard ? `card ${usedCard}` : 'no card accepted',
    );

    // ---- Step 4: 3DS / OTP (Razorpay test mode) --------------------------
    // Razorpay's test 3DS page either asks for an OTP (a random 4-10 digit
    // value succeeds) or offers explicit Success/Failure buttons. Both can
    // appear in the checkout frame or in a new tab.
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

    let authDone = false;
    let otpDone = false;
    for (let i = 0; i < 45; i++) {
      // If the app already flipped to its unlocked state, we're done.
      const joined = (await allNames(page)).join(' | ');
      if (/congratulations|you got the project|download project/i.test(joined)) {
        authDone = true;
        break;
      }

      // Inline OTP step (Razorpay's test ACS shows the OTP field inside the
      // same checkout frame, next to the card form).
      if (!otpDone) {
        const otp = await findInAnyFrame([
          'input[name="otp"]',
          'input[data-testid*="otp" i]',
          'input[placeholder*="otp" i]',
          'input[autocomplete="one-time-code"]',
        ]);
        if (otp) {
          log(`   [pay] OTP input found in ${otp.f.url().slice(0, 70)}`);
          const btns = await otp.f
            .$$eval('button', (els) =>
              els.map((e) => ({
                t: (e.textContent || '').trim(),
                id: e.getAttribute('data-testid'),
                cls: (e.className || '').toString().slice(0, 50),
              })),
            )
            .catch(() => []);
          log(`   [pay] OTP screen buttons: ${JSON.stringify(btns).slice(0, 600)}`);
          const otpHtml = await otp.f
            .evaluate(() => {
              const inp = document.querySelector('input[name="otp"]');
              if (!inp) return '';
              let el = inp;
              for (let i = 0; i < 7 && el; i++) el = el.parentElement;
              return el ? el.outerHTML.replace(/\s+/g, ' ').slice(0, 3000) : '';
            })
            .catch(() => '');
          log(`   [pay] OTP section html: ${otpHtml}`);

          const OTP = process.env.TEST_OTP || '1234';
          let ok = false;
          try {
            await otp.el.fill(OTP, { timeout: 4000 });
            ok = (await otp.el.inputValue()) === OTP;
          } catch {}
          if (!ok) {
            await otp.el.click({ timeout: 8000 }).catch(() => {});
            await page.keyboard.type(OTP, { delay: 120 });
          }
          const boxes = await otp.f.$$('input[maxlength="1"]').catch(() => []);
          if (boxes.length > 1) {
            for (let b = 0; b < boxes.length && b < OTP.length; b++) {
              await boxes[b].fill(OTP[b], { timeout: 3000 }).catch(() => {});
            }
          }
          await sleep(800);
          const valsAfter = await otp.f
            .$$eval('input', (els) => els.map((e) => e.value))
            .catch(() => []);
          log(`   [pay] OTP values after typing: ${JSON.stringify(valsAfter).slice(0, 160)}`);
          await shot(page, 'pay-06-otp');

          const clickIf = async (loc) => {
            if (await loc.isVisible().catch(() => false)) {
              await loc.click({ timeout: 8000 }).catch(() => {});
              return true;
            }
            return false;
          };
          // Submit the inline OTP. Prefer the primary CTA / "Continue" —
          // never "Pay on bank's page", which opens a redirect 3DS tab.
          const paid =
            (await clickIf(otp.f.locator('[data-testid="bottom-cta-button"]').first())) ||
            (await clickIf(otp.f.locator('button', { hasText: /^continue$/i }).first())) ||
            (await clickIf(otp.f.locator('button', { hasText: /^submit$/i }).first())) ||
            (await clickIf(otp.f.locator('button', { hasText: /^pay$/i }).first()));
          if (!paid) await page.keyboard.press('Enter').catch(() => {});
          log(`   [pay] submitted OTP (clicked=${paid})`);
          otpDone = true;
          await sleep(7000);
          log(`   [pay] after OTP, frame text: ${(await frameText()).slice(0, 400)}`);
          continue;
        }
      }

      // Mock bank page with explicit Success/Failure buttons.
      const succ = await findInAnyFrame([
        '[data-testid="pay-success"]',
        'button:has-text("Success")',
        'button:has-text("Confirm Payment")',
        'a:has-text("Success")',
      ]);
      if (succ) {
        log(`   [pay] clicking success control (${succ.sel})`);
        await succ.el.click({ timeout: 8000 }).catch(() => {});
        authDone = true;
        await sleep(8000);
        break;
      }
      await sleep(1500);
    }
    if (!authDone) {
      log('   [pay] no app success, OTP input, or explicit success control appeared');
      for (const p of context.pages()) {
        log(
          `   [pay] page ${p.url().slice(0, 80)} frames=${JSON.stringify(
            p.frames().map((f) => f.url().slice(0, 70)),
          )}`,
        );
      }
      await dumpControls(frame, 'no-otp');
    }

    // ---- Step 5: wait for the app's own server-verified confirmation -----
    let unlocked = false;
    for (let i = 0; i < 60; i++) {
      const joined = (await allNames(page)).join(' | ');
      if (/congratulations|you got the project|download project/i.test(joined)) {
        unlocked = true;
        break;
      }
      await sleep(2000);
      if (i === 15) await shot(page, 'pay-07-waiting-unlock');
    }
    check(
      'App shows server-verified success (Congratulations / Download Project)',
      unlocked,
      unlocked ? '' : 'no success copy within ~2min',
    );
    await shot(page, 'pay-08-unlocked');
    log(`   [pay] visible after payment: ${JSON.stringify((await allNames(page)).slice(0, 40))}`);

    // ---- Step 6: Download Project yields the ZIP ------------------------
    if (unlocked) {
      const dlPromise = page.waitForEvent('download', { timeout: 30000 }).catch(() => null);
      const dlNode = await waitNamed(page, 'Download Project', { timeout: 20000 }).catch(() => null);
      if (dlNode) {
        await clickNode(page, dlNode, 'Download Project');
        const download = await dlPromise;
        check('Download Project produced a file download', !!download);
        if (download) {
          const fname = download.suggestedFilename();
          check('Downloaded file is a .zip archive', /\.zip$/i.test(fname), fname);
          await download
            .saveAs(path.resolve('tool/ui-e2e/shots/downloaded-project.zip'))
            .catch(() => {});
          const size = fs.statSync(path.resolve('tool/ui-e2e/shots/downloaded-project.zip')).size;
          check('Downloaded ZIP is non-empty', size > 0, `${size} bytes`);
        }
      } else {
        check('Download Project button is present after success', false);
      }
    }
  } else {
    log('   [pay] no contactNumber input found; dumping full form');
  }
} catch (e) {
  check('Payment flow reached a terminal state', false, String(e?.message || e));
  await shot(page, 'pay-99-failure');
  log('   [visible]', JSON.stringify(await allNames(page).catch(() => [])));
} finally {
  const passed = checks.filter((c) => c.ok).length;
  log(`\n==== PAY CHECKS: ${passed}/${checks.length} passed ====`);
  log(`   create-order statuses=${JSON.stringify(orderStatuses)} verify statuses=${JSON.stringify(verifyStatuses)}`);
  log(`   razorpay api requests=${JSON.stringify([...new Set(rzpRequests)], null, 0)}`);
  if (rzpFailures.length) log(`   razorpay FAILURES=${JSON.stringify(rzpFailures, null, 0)}`);
  for (const c of checks) log(`  ${c.ok ? 'PASS' : 'FAIL'}  ${c.name}${c.detail ? ` :: ${c.detail}` : ''}`);
  await browser.close().catch(() => {});
}
