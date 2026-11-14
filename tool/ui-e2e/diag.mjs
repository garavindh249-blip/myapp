import { chromium } from 'playwright-core';
import fs from 'node:fs';
import path from 'node:path';

const APP_URL = process.env.APP_URL || 'http://127.0.0.1:7357';
const CHROME_PATH =
  process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.launch({
  executablePath: CHROME_PATH,
  headless: process.env.HEADLESS === '1',
  args: ['--window-size=520,960'],
});
const page = await browser.newPage({ viewport: { width: 500, height: 920 } });
page.on('console', (m) => {
  const t = m.text();
  if (/error|exception|denied|fail|flutter/i.test(t)) console.log(`[browser:${m.type()}]`, t.slice(0, 240));
});
page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e)));

await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 180000 });
console.log('loaded, waiting 8s for flutter boot...');
await sleep(8000);

async function snap(tag) {
  const info = await page.evaluate(() => {
    const q = (s) => document.querySelector(s);
    const qa = (s) => Array.from(document.querySelectorAll(s));
    const phrase = q('flt-semantics-placeholder');
    const sem = qa('flt-semantics');
    const sample = sem.slice(0, 8).map((e) => e.outerHTML.slice(0, 200));
    return {
      title: document.title,
      bodyText: document.body.innerText.slice(0, 300),
      hasGlassPane: !!q('flt-glass-pane'),
      hasSceneHost: !!q('flt-scene-host'),
      hasAnnounceHost: !!q('flt-announcement-host'),
      placeholder: phrase ? phrase.outerHTML.slice(0, 400) : null,
      placeholderBox: phrase ? JSON.stringify(phrase.getBoundingClientRect()) : null,
      semanticsCount: sem.length,
      semanticsSample: sample,
      allTags: [...new Set(qa('flt-glass-pane *').map((e) => e.tagName))].slice(0, 40),
    };
  });
  console.log(`\n===== ${tag} =====`);
  console.log(JSON.stringify(info, null, 2));
  return info;
}

await snap('before-enable');

// Try several ways to enable accessibility.
console.log('\n--- clicking placeholder (Playwright force click) ---');
const ph = page.locator('flt-semantics-placeholder');
if ((await ph.count()) > 0) {
  await ph.first().click({ force: true, timeout: 5000 }).catch((e) => console.log('force click err', e.message));
} else {
  console.log('no placeholder found');
}
await sleep(2000);
await snap('after-click');

console.log('\n--- dispatching pointerdown/up + click via evaluate ---');
await page
  .evaluate(() => {
    const el = document.querySelector('flt-semantics-placeholder');
    if (!el) return 'no placeholder';
    const opts = { bubbles: true, cancelable: true, composed: true };
    el.dispatchEvent(new PointerEvent('pointerdown', opts));
    el.dispatchEvent(new PointerEvent('pointerup', opts));
    el.dispatchEvent(new MouseEvent('mousedown', opts));
    el.dispatchEvent(new MouseEvent('mouseup', opts));
    el.click();
    return 'dispatched';
  })
  .then((r) => console.log('dispatch result:', r));
await sleep(2000);
await snap('after-dispatch');

console.log('\n--- accessibility snapshot ---');
try {
  const ax = await page.accessibility.snapshot();
  console.log(JSON.stringify(ax, null, 2).slice(0, 4000));
} catch (e) {
  console.log('ax error', e.message);
}

await page.screenshot({ path: path.resolve('tool/ui-e2e/shots/diag.png') });
console.log('\nscreenshot -> tool/ui-e2e/shots/diag.png');
await browser.close();
