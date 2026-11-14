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
await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 120000 });
await page.waitForSelector('flt-semantics-placeholder', { timeout: 60000 });
await sleep(4000);
await page.evaluate(() => { const el=document.querySelector('flt-semantics-placeholder'); if(el){el.style.left='10px';el.style.top='10px';el.style.width='60px';el.style.height='60px';el.style.zIndex='999999';} });
const pb = await page.locator('flt-semantics-placeholder').boundingBox();
await page.mouse.click(pb.x+pb.width/2, pb.y+pb.height/2);
await sleep(3000);
const nodes = await page.$$eval('flt-semantics', (els) => els.map((e)=>{const r=e.getBoundingClientRect();return {text:(e.textContent||'').trim().slice(0,30),role:e.getAttribute('role')||'',tar:e.hasAttribute('flt-tappable'),y:Math.round(r.y),x:Math.round(r.x),w:Math.round(r.width),h:Math.round(r.height)};}));
const skip = nodes.find((n)=>n.role==='button'&&n.text.includes('Skip login'));
await page.mouse.click(skip.x+skip.w/2, skip.y+skip.h/2);
await sleep(8000);

console.log('location before:', await page.evaluate(() => location.href));

// Bottom-region raw nodes.
const bottom = await page.$$eval('flt-semantics', (els) => els.map((e)=>{const r=e.getBoundingClientRect();return {tag:e.tagName,text:(e.textContent||'').trim().slice(0,30),role:e.getAttribute('role')||'',aria:e.getAttribute('aria-label')||'',tar:e.hasAttribute('flt-tappable'),y:Math.round(r.y),x:Math.round(r.x),w:Math.round(r.width),h:Math.round(r.height)};}).filter((n)=>n.y>780));
console.log('BOTTOM NODES:', JSON.stringify(bottom, null, 1));

// Dismiss the notification banner if present, then try hash navigation.
const dismiss = nodes.find((n)=>n.role==='button'&&n.text.trim()==='Dismiss');
if (dismiss) { await page.mouse.click(dismiss.x+dismiss.w/2, dismiss.y+dismiss.h/2); await sleep(1000); }

await page.evaluate(() => { location.hash = '/collection'; });
await sleep(4000);
console.log('location after hash:', await page.evaluate(() => location.href));
const texts = await page.$$eval('flt-semantics', (els) => [...new Set(els.map((e)=>(e.textContent||'').trim()).filter(Boolean))]);
console.log('TEXTS after hash nav:', JSON.stringify(texts.slice(0, 40), null, 1));
await page.screenshot({ path: 'tool/ui-e2e/shots/diag7.png' });
await browser.close();
