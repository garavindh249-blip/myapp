import { chromium } from 'playwright-core';

const CDP_URL = process.env.CDP_URL || 'http://127.0.0.1:55275';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.connectOverCDP(CDP_URL);
const contexts = browser.contexts();
console.log('contexts:', contexts.length);
let target = null;
for (const ctx of contexts) {
  for (const pg of ctx.pages()) {
    console.log('page:', pg.url());
    if (pg.url().includes('7357')) target = pg;
  }
}
if (!target) {
  console.log('no 7357 page; opening one');
  const ctx = contexts[0] ?? (await browser.newContext());
  target = await ctx.newPage();
  await target.goto('http://127.0.0.1:7357', { waitUntil: 'domcontentloaded' });
}

const t0 = Date.now();
let last = '';
for (let i = 0; i < 60; i++) {
  const n = await target.evaluate(() => {
    const q = (s) => document.querySelectorAll(s).length;
    return { view: q('flutter-view'), canvas: q('canvas'), sem: q('flt-semantics-placeholder') };
  });
  const sig = `view=${n.view} canvas=${n.canvas} sem=${n.sem}`;
  if (sig !== last) {
    console.log(`[+${((Date.now() - t0) / 1000).toFixed(0)}s] ${sig}`);
    last = sig;
  }
  if (n.view > 0 && n.canvas > 0) {
    console.log('APP RENDERED in flutter-launched Chrome');
    break;
  }
  await sleep(3000);
}
await target.screenshot({ path: 'tool/ui-e2e/shots/cdp-probe.png' });
await browser.close();
