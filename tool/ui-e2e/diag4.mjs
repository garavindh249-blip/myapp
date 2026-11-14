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
    '--window-size=520,960',
  ],
});
const page = await browser.newPage({ viewport: { width: 500, height: 920 } });
page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e).slice(0, 300)));

await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });
await page.waitForSelector('flt-semantics-placeholder', { timeout: 60000 });
await sleep(6000); // let auth restore + first frame settle

// Move the 1x1 placeholder to a clickable box so we can send a TRUSTED click.
await page.evaluate(() => {
  const el = document.querySelector('flt-semantics-placeholder');
  if (!el) return;
  el.style.left = '10px';
  el.style.top = '10px';
  el.style.width = '60px';
  el.style.height = '60px';
  el.style.zIndex = '999999';
});
await page.mouse.move(40, 40);
await page.mouse.click(40, 40);
console.log('sent trusted click on placeholder');

let labels = [];
for (let i = 0; i < 30; i++) {
  labels = await page.evaluate(() => {
    const sem = Array.from(document.querySelectorAll('flt-semantics'));
    return sem
      .map((e) => (e.getAttribute('aria-label') || '').trim())
      .filter(Boolean);
  });
  if (labels.length > 0) break;
  await sleep(1000);
}
console.log('labels after trusted click:', JSON.stringify(labels.slice(0, 40), null, 2));

const structure = await page.evaluate(() => {
  const sem = Array.from(document.querySelectorAll('flt-semantics'));
  return sem.slice(0, 30).map((e) => e.outerHTML.slice(0, 220));
});
console.log('semantics nodes:\n' + structure.join('\n'));

await page.screenshot({ path: 'tool/ui-e2e/shots/diag4.png' });
await browser.close();
