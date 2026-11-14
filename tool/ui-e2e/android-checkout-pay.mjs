// Completes the NATIVE Android Razorpay TEST checkout by driving the checkout
// WebView's DOM over CDP (see android-cdp.mjs for why raw CDP, not Playwright).
//
// The checkout is an SPA that does full navigations between steps, which wipes
// any page-injected helper — so every step re-injects it and the driver acts as
// a small state machine over the visible copy instead of a fixed script.
//
// Preconditions:
//   adb forward tcp:9222 localabstract:webview_devtools_remote_<app-pid>
//   The app is showing the Razorpay checkout for an order.
//
// Usage: node tool/ui-e2e/android-checkout-pay.mjs
// Env: PAY_METHOD (netbanking), CONTACT_NUMBERS, TIMEOUT_SEC (default 180)
import { openTarget } from './android-cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const METHOD = (process.env.PAY_METHOD || 'netbanking').toLowerCase();
const TIMEOUT_MS = Number(process.env.TIMEOUT_SEC || 180) * 1000;

const code = await openTarget();
console.log(`[cdp] url=${code.url.slice(0, 80)}`);

const HELPER = `
(() => {
  if (window.__rzp) return 'cached';
  window.__rzp = {
    visible(el) { return !!(el && (el.offsetWidth || el.offsetHeight || el.getClientRects().length)); },
    all(sel) { return [...document.querySelectorAll(sel)]; },
    byTestId(id) { return this.all('[data-testid="'+id+'"]').find(e => this.visible(e)) || null; },
    btn(text) {
      const t = text.toLowerCase();
      return this.all('button, [role="button"]').find(e => this.visible(e) && (e.innerText||'').trim().toLowerCase() === t) || null;
    },
    click(el) { if (!el) return false; el.click(); return true; },
    clickTestId(id) { return this.click(this.byTestId(id)); },
    clickAnyTestId(ids) { for (const id of ids) { if (this.clickTestId(id)) return id; } return null; },
    clickBtn(text) { return this.click(this.btn(text)); },
    clickAnyBtn(texts) { for (const t of texts) { if (this.clickBtn(t)) return t; } return null; },
    setInput(sel, value) {
      const el = document.querySelector(sel);
      if (!el) return false;
      const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
      setter.call(el, value);
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
      return true;
    },
    testids() { return [...new Set(this.all('[data-testid]').map(e => e.getAttribute('data-testid')))]; },
    labels() { return this.all('button, [role="button"], a, li').filter(e => this.visible(e)).map(e => (e.innerText||'').trim().slice(0,30)).filter(Boolean); },
  };
  return 'injected';
})()
`;

async function run(js) {
  await code.evaluate(HELPER);
  return code.evaluate(js);
}
const bodyText = () =>
  run("document.body ? document.body.innerText.replace(/\\s+/g,' ').slice(0,900) : ''");

const deadline = Date.now() + TIMEOUT_MS;
// The mock bank page's own copy contains the word "successful", so success is
// recognised only by the terminal screens, never by the word alone.
const done = (t) =>
  /congratulations|you got the project|download project|payment successful/i.test(t) &&
  !/payment options/i.test(t) &&
  !/demo bank page/i.test(t);

let contactsTried = false;
let bankTried = false;

while (Date.now() < deadline) {
  const t = await bodyText();
  console.log(`[state] ${t.slice(0, 220)}`);

  // Success page reached inside the checkout.
  if (done(t)) {
    console.log('[pay] checkout reports success');
    break;
  }

  // 1. Contact screen.
  if (/enter mobile number|contact details/i.test(t)) {
    const contacts = (process.env.CONTACT_NUMBERS || '8123456789,7012345678,9876543210').split(',');
    let ok = false;
    for (const num of contacts) {
      if (!(await run(`!!window.__rzp.byTestId('contactNumber')`))) break;
      await run(`window.__rzp.setInput('input[data-testid="contactNumber"]', ${JSON.stringify(num)})`);
      await sleep(350);
      await run(`window.__rzp.clickBtn('Continue') || window.__rzp.clickAnyTestId(['bottom-cta-button'])`);
      await sleep(3500);
      if (!/valid mobile number/i.test(await bodyText())) { ok = true; console.log(`[pay] contact ${num} accepted`); break; }
      console.log(`[pay] contact ${num} rejected`);
    }
    contactsTried = true;
    continue;
  }

  // 2. Payment-method options screen: pick the tile then Continue.
  if (/payment options/i.test(t)) {
    const tile = await run(`window.__rzp.clickTestId(${JSON.stringify(METHOD)}) ? ${JSON.stringify(METHOD)} : null`);
    if (tile) {
      console.log(`[pay] clicked ${METHOD} tile`);
      await sleep(1200);
    }
    await run(`window.__rzp.clickAnyTestId(['bottom-cta-button']) || window.__rzp.clickBtn('Continue')`);
    await sleep(4000);
    continue;
  }

  // 3. Mock bank / wallet "Success" page.
  const success = await run(
    `window.__rzp.clickAnyTestId(['pay-success']) ||
     window.__rzp.clickAnyBtn(['success','click to success','complete payment','pay now'])`,
  );
  if (success) {
    console.log(`[pay] clicked success control: '${success}'`);
    await sleep(9000);
    continue;
  }

  // 4. Bank chooser (netbanking).
  if (METHOD === 'netbanking' && !bankTried) {
    bankTried = true;
    console.log(`[pay] testids: ${JSON.stringify(await run('window.__rzp.testids()')).slice(0, 700)}`);
    console.log(`[pay] labels: ${JSON.stringify(await run('window.__rzp.labels()')).slice(0, 400)}`);
    const bank =
      (await run(`window.__rzp.clickAnyTestId(['bank-item','bank-list'])`)) ||
      (await run(`window.__rzp.clickBtn('Canara Bank') ? 'Canara Bank' : null`));
    await sleep(2500);
    await run(`window.__rzp.clickAnyTestId(['bottom-cta-button']) || window.__rzp.clickBtn('Continue')`);
    console.log(`[pay] bank step clicked: ${bank}`);
    await sleep(6000);
    continue;
  }

  await sleep(1500);
}

console.log(`[final] body: ${await bodyText()}`);
code.close();
