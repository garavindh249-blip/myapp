import { chromium } from 'playwright-core';

const APP_URL = process.env.APP_URL || 'http://127.0.0.1:7357';
const CHROME_PATH =
  process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.launch({
  executablePath: CHROME_PATH,
  headless: process.env.HEADLESS !== '0',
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
const page = await browser.newPage({ viewport: { width: 500, height: 920 } });
page.on('console', (m) => console.log(`[console:${m.type()}]`, m.text().slice(0, 400)));
page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e).slice(0, 400)));
page.on('requestfailed', (r) =>
  console.log('[requestfailed]', r.url().slice(0, 200), r.failure()?.errorText || ''),
);

console.log('goto', APP_URL);
await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });

const t0 = Date.now();
let info = {};
while (Date.now() - t0 < 180000) {
  info = await page
    .evaluate(() => ({
      glass: !!document.querySelector('flt-glass-pane'),
      scene: !!document.querySelector('flt-scene-host'),
      sem: document.querySelectorAll('flt-semantics').length,
      ph: !!document.querySelector('flt-semantics-placeholder'),
      canvas: document.querySelectorAll('canvas').length,
      bodyChildren: Array.from(document.body.children).map((c) => c.tagName).join(','),
    }))
    .catch(() => ({}));
  if (info.glass || info.canvas || info.ph || info.sem) {
    console.log(`engine up after ${((Date.now() - t0) / 1000).toFixed(1)}s`, JSON.stringify(info));
    break;
  }
  await sleep(1500);
}
if (!info.glass && !info.canvas && !info.ph && !info.sem) {
  console.log('ENGINE NEVER BOOTED after 180s. last=', JSON.stringify(info));
}

await sleep(3000);
console.log(
  'placeholder html:',
  await page.evaluate(() => {
    const el = document.querySelector('flt-semantics-placeholder');
    return el ? el.outerHTML.slice(0, 400) : null;
  }),
);

// Enable semantics: click placeholder through the real DOM handler.
const clicked = await page.evaluate(() => {
  const el = document.querySelector('flt-semantics-placeholder');
  if (!el) return false;
  el.click();
  return true;
});
console.log('placeholder clicked =', clicked);
await sleep(3000);

const labels = await page.evaluate(() => {
  const sem = Array.from(document.querySelectorAll('flt-semantics'));
  const withLabel = sem
    .map((e) => ({
      label: (e.getAttribute('aria-label') || '').trim(),
      role: e.getAttribute('role') || '',
    }))
    .filter((n) => n.label);
  return {
    total: sem.length,
    withLabel: withLabel.length,
    sample: withLabel.slice(0, 50),
  };
});
console.log('SEMANTICS:', JSON.stringify(labels, null, 2));

await page.screenshot({ path: 'tool/ui-e2e/shots/diag3.png' });
await browser.close();
