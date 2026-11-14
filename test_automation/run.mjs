import { chromium } from '/home/aravind-inc5850/Desktop/App/myapp/node_modules/playwright/index.mjs';
const browser = await chromium.launch({ headless: false, viewport: { width: 430, height: 900 } });
const page = await browser.newPage({ viewport: { width: 430, height: 900 } });
const consoleLogs = [];
page.on('console', m => consoleLogs.push(`[${m.type()}] ${m.text()}`));
const network = [];
page.on('response', async r => {
  const u = r.url();
  if (u.includes('razorpay') || u.includes('purchase-status') || u.includes('project-auto-reply') || u.includes('create-order') || u.includes('verify-payment')) {
    let body = '';
    try { body = await r.text(); } catch {}
    network.push({ url: u, status: r.status(), body: body.slice(0,800) });
  }
});
await page.goto('http://127.0.0.1:15001', { waitUntil: 'networkidle', timeout: 60000 });
await page.waitForTimeout(4000);
// enable semantics
await page.click('flt-semantics-placeholder', { timeout: 5000 }).catch(()=>{});
await page.waitForTimeout(2000);
await page.screenshot({ path: '/tmp/scratchpad/01_login.png' });
// find by role button name
const testLogin = page.getByRole('button', { name: /Test Login/i });
console.log('Test Login count', await testLogin.count());
await testLogin.first().click({ timeout: 10000 }).catch(e => console.log('click err', e.message));
await page.waitForTimeout(7000);
await page.screenshot({ path: '/tmp/scratchpad/02_after_login.png' });
const pay = page.getByRole('button', { name: /Pay to Claim/i });
console.log('Pay count', await pay.count());
if (await pay.count() > 0) {
  await pay.first().click({ timeout: 10000 }).catch(e => console.log('pay click err', e.message));
  await page.waitForTimeout(2000);
  await page.screenshot({ path: '/tmp/scratchpad/03_pay_2s.png' });
  await page.waitForTimeout(3000);
  await page.screenshot({ path: '/tmp/scratchpad/04_pay_5s.png' });
}
console.log('=== CONSOLE ===');
consoleLogs.forEach(l => console.log(l));
console.log('=== NETWORK ===');
network.forEach(n => console.log(JSON.stringify(n)));
await page.waitForTimeout(8000);
await browser.close();
