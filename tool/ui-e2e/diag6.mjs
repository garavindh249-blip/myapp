import { chromium } from 'playwright-core';
const APP_URL = process.env.APP_URL || 'http://127.0.0.1:7357';
const CHROME_PATH = process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.launch({
  executablePath: CHROME_PATH,
  headless: process.env.HEADLESS !== '0',
  args: ['--enable-unsafe-swiftshader', '--window-size=520,960'],
});
const page = await browser.newPage({ viewport: { width: 500, height: 920 } });
page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e).slice(0, 200)));
await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });
await page.waitForSelector('flt-semantics-placeholder', { timeout: 60000 });
await sleep(4000);
await page.evaluate(() => {
  const el = document.querySelector('flt-semantics-placeholder');
  if (el) { el.style.left='10px'; el.style.top='10px'; el.style.width='60px'; el.style.height='60px'; el.style.zIndex='999999'; }
});
const box = await page.locator('flt-semantics-placeholder').boundingBox();
await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
await sleep(3000);

// click Skip login
const nodes = await page.$$eval('flt-semantics', (els) => els.map((e) => {
  const r = e.getBoundingClientRect();
  return { text: (e.textContent||'').trim(), role: e.getAttribute('role')||'', tappable: e.hasAttribute('flt-tappable'), leaf: !e.querySelector('flt-semantics'), cx: r.x+r.width/2, cy: r.y+r.height/2, w: r.width, h: r.height };
}));
const skip = nodes.find((n) => n.role === 'button' && n.text.includes('Skip login'));
await page.mouse.click(skip.cx, skip.cy);
console.log('clicked skip login, waiting for home...');
await sleep(8000);

const dump = await page.$$eval('flt-semantics', (els) => els.map((e) => {
  const r = e.getBoundingClientRect();
  return { text: (e.textContent||'').trim().slice(0,45), role: e.getAttribute('role')||'', tappable: e.hasAttribute('flt-tappable'), leaf: !e.querySelector('flt-semantics'), y: Math.round(r.y), x: Math.round(r.x), w: Math.round(r.width), h: Math.round(r.height) };
}).filter((n) => n.text && n.w>0 && n.h>0).sort((a,b)=>a.y-b.y));
console.log(JSON.stringify(dump, null, 1));
await browser.close();
