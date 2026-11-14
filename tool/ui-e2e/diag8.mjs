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
page.on('pageerror', (e) => console.log('[pageerror]', String(e.message || e).slice(0, 300)));
page.on('console', (m) => { const t = m.text(); if (/error|exception|denied|fail|unawaited|PERMISSION/i.test(t)) console.log(`[b:${m.type()}]`, t.slice(0, 300)); });
await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });
await page.waitForSelector('flt-semantics-placeholder', { timeout: 60000 });
await sleep(4000);
await page.evaluate(() => { const el = document.querySelector('flt-semantics-placeholder'); if (el) { el.style.left='10px'; el.style.top='10px'; el.style.width='60px'; el.style.height='60px'; el.style.zIndex='999999'; } });
const pb = await page.locator('flt-semantics-placeholder').boundingBox();
await page.mouse.click(pb.x + pb.width / 2, pb.y + pb.height / 2);
await sleep(3000);
const get = () => page.$$eval('flt-semantics', (els) => els.map((e) => { const r = e.getBoundingClientRect(); return { text: (e.textContent || '').trim().slice(0, 40), aria: (e.getAttribute('aria-label') || '').slice(0, 40), role: e.getAttribute('role') || '', tar: e.hasAttribute('flt-tappable'), leaf: !e.querySelector('flt-semantics'), y: Math.round(r.y), x: Math.round(r.x), w: Math.round(r.width), h: Math.round(r.height) }; }));
const nodes = await get();
const skip = nodes.find((n) => n.role === 'button' && n.text.includes('Skip login'));
await page.mouse.click(skip.x + skip.w / 2, skip.y + skip.h / 2);
await sleep(7000);
const nav = (await get()).find((n) => n.role === 'tab' && n.aria === 'Collection');
await page.mouse.click(nav.x + nav.w / 2, nav.y + nav.h / 2);
await sleep(8000);
const dump = (await get()).filter((n) => n.w > 0 && n.h > 0 && (n.text || n.aria)).sort((a, b) => a.y - b.y || a.x - b.x);
console.log(JSON.stringify(dump, null, 1));
await page.screenshot({ path: 'tool/ui-e2e/shots/diag8.png' });
await browser.close();
