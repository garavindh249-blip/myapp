import pkg from './node_modules/playwright-core/index.js';
const { chromium } = pkg;
const CDP_URL = process.env.CDP_URL || 'ws://127.0.0.1:33999/devtools/page/6E02AD8D85AE94E0105CFC3731FABD06';
(async () => {
  const browser = await chromium.connectOverCDP(CDP_URL);
  const page = browser.contexts()[0].pages()[0];
  const errs = [];
  page.on('console', msg => { if (msg.type() === 'error') errs.push(msg.text()); });
  page.on('pageerror', e => errs.push('pageerror: ' + e.message));
  await page.goto('http://localhost:5187/');
  await page.waitForTimeout(4000);
  const titles = await page.title();
  const nodes = await page.locator('body').evaluate(el => {
    const out = [];
    const walk = (n) => {
      const t = n.textContent?.trim();
      if (t && n.children.length === 0) out.push(t.slice(0, 80));
      for (const c of n.children) walk(c);
    };
    walk(el);
    return out;
  });
  console.log('TITLE:', titles);
  console.log('NODES:', JSON.stringify(nodes.slice(0, 40)));
  console.log('CONSOLE_ERRORS:', JSON.stringify(errs.slice(0, 20)));
  await browser.close();
})().catch(e => { console.error('ERR', e.message); process.exit(1); });
