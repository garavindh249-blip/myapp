import { chromium } from 'playwright-core';

const APP_URL = process.env.APP_URL || 'http://127.0.0.1:7357';
const CHROME_PATH =
  process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.launch({
  executablePath: CHROME_PATH,
  headless: process.env.HEADLESS !== '0',
  args: ['--enable-unsafe-swiftshader', '--window-size=520,960'],
});
const page = await browser.newPage({ viewport: { width: 500, height: 920 } });
await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });
await page.waitForSelector('flt-semantics-placeholder', { timeout: 60000 });
await sleep(6000);
await page.evaluate(() => {
  const el = document.querySelector('flt-semantics-placeholder');
  if (el) {
    el.style.left = '10px';
    el.style.top = '10px';
    el.style.width = '60px';
    el.style.height = '60px';
    el.style.zIndex = '999999';
  }
});
await page.mouse.click(40, 40);
await sleep(5000);

const dump = await page.evaluate(() => {
  const sem = Array.from(document.querySelectorAll('flt-semantics'));
  return sem.map((e) => {
    const attrs = {};
    for (const a of e.attributes) attrs[a.name] = a.value;
    return {
      id: e.id,
      role: attrs.role || '',
      ariaLabel: attrs['aria-label'] || null,
      text: (e.textContent || '').trim().slice(0, 80),
      attrs: Object.keys(attrs).join(','),
      html: e.outerHTML.slice(0, 300),
    };
  });
});
console.log(JSON.stringify(dump, null, 2));
await browser.close();
