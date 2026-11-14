import { chromium } from 'playwright-core';

const APP_URL = process.env.APP_URL || 'http://127.0.0.1:7357';
const CHROME_PATH =
  process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.launch({
  executablePath: CHROME_PATH,
  headless: process.env.HEADLESS === '1',
  args: ['--enable-unsafe-swiftshader', '--window-size=520,960'],
});
const page = await browser.newPage({ viewport: { width: 500, height: 920 } });
page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e).slice(0, 300)));

console.log('goto', APP_URL);
await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });

const t0 = Date.now();
let last = '';
const deadline = Date.now() + 8 * 60 * 1000;
while (Date.now() < deadline) {
  const n = await page.evaluate(() => {
    const q = (s) => document.querySelectorAll(s).length;
    return {
      view: q('flutter-view'),
      canvas: q('canvas'),
      sem: q('flt-semantics-placeholder') + q('flt-semantics'),
    };
  });
  const sig = `view=${n.view} canvas=${n.canvas} sem=${n.sem}`;
  if (sig !== last) {
    console.log(`[+${((Date.now() - t0) / 1000).toFixed(0)}s] ${sig}`);
    last = sig;
  }
  if (n.view > 0 && n.canvas > 0) {
    console.log(`[+${((Date.now() - t0) / 1000).toFixed(0)}s] APP RENDERED`);
    break;
  }
  await sleep(5000);
}
await page.screenshot({ path: 'tool/ui-e2e/shots/diag-warmup.png' });
await browser.close();
