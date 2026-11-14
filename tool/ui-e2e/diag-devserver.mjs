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

page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e).slice(0, 400)));
page.on('console', (m) => console.log(`[c:${m.type()}]`, m.text().slice(0, 400)));
page.on('requestfailed', (r) =>
  console.log('[reqfail]', r.url().slice(0, 160), '->', r.failure()?.errorText),
);
page.on('response', (r) => {
  if (r.status() >= 400) console.log('[resp]', r.status(), r.url().slice(0, 160));
});

console.log('goto', APP_URL);
try {
  await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });
} catch (e) {
  console.log('goto error:', e.message.slice(0, 200));
}
await sleep(45000);

const info = await page.evaluate(() => {
  const q = (s) => document.querySelectorAll(s).length;
  return {
    title: document.title,
    readyState: document.readyState,
    bodyText: (document.body.innerText || '').slice(0, 300),
    flutterView: q('flutter-view'),
    glassPane: q('flt-glass-pane'),
    semanticsPlaceholder: q('flt-semantics-placeholder'),
    semantics: q('flt-semantics'),
    canvas: q('canvas'),
    scripts: Array.from(document.scripts).map((s) => s.src || 'inline').slice(-6),
    hasFlutterLoader: typeof window._flutter !== 'undefined',
  };
});
console.log(JSON.stringify(info, null, 1));
await page.screenshot({ path: 'tool/ui-e2e/shots/diag-devserver.png' });
await browser.close();
