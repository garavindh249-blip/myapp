import { chromium } from 'playwright-core';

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
page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e)));
page.on('console', (m) => {
  const t = m.text();
  if (/error|exception|denied|fail/i.test(t)) console.log(`[browser:${m.type()}]`, t.slice(0, 240));
});

await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 180000 });

const t0 = Date.now();
let ready = false;
while (Date.now() - t0 < 180000) {
  const s = await page
    .evaluate(() => ({
      glass: !!document.querySelector('flt-glass-pane'),
      sem: document.querySelectorAll('flt-semantics').length,
      ph: !!document.querySelector('flt-semantics-placeholder'),
      canvas: document.querySelectorAll('canvas').length,
    }))
    .catch(() => ({}));
  if (s.glass || s.canvas || s.ph) {
    console.log(`engine detected after ${((Date.now() - t0) / 1000).toFixed(1)}s:`, JSON.stringify(s));
    ready = true;
    break;
  }
  await sleep(2000);
}
console.log('ready =', ready);
await sleep(3000);

const phInfo = await page.evaluate(() => {
  const el = document.querySelector('flt-semantics-placeholder');
  return el
    ? { html: el.outerHTML.slice(0, 500), box: JSON.stringify(el.getBoundingClientRect()) }
    : null;
});
console.log('placeholder:', JSON.stringify(phInfo, null, 2));

// Enable accessibility exactly once.
await page.evaluate(() => {
  const el = document.querySelector('flt-semantics-placeholder');
  if (el) el.click();
  return !!el;
});
await sleep(3000);

const dump = await page.evaluate(() => {
  const sem = Array.from(document.querySelectorAll('flt-semantics'));
  const nodes = sem.map((e) => {
    const r = e.getBoundingClientRect();
    return {
      label: (e.getAttribute('aria-label') || '').trim(),
      role: e.getAttribute('role') || '',
      id: e.getAttribute('flt-semantics-identifier') || '',
      x: Math.round(r.x),
      y: Math.round(r.y),
      w: Math.round(r.width),
      h: Math.round(r.height),
    };
  });
  return {
    count: sem.length,
    withLabel: nodes.filter((n) => n.label).length,
    labels: nodes.filter((n) => n.label).map((n) => `${n.role}|${n.label}|${n.x},${n.y},${n.w}x${n.h}`).slice(0, 80),
  };
});
console.log('SEMANTICS:', JSON.stringify(dump, null, 2));

await page.screenshot({ path: 'tool/ui-e2e/shots/diag2.png' });
console.log('shot -> tool/ui-e2e/shots/diag2.png');
await browser.close();
