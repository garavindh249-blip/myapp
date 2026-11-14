// Probe the native Android Razorpay checkout WebView's DOM through CDP.
import { openTarget } from './android-cdp.mjs';

const code = await openTarget();
console.log(`url=${code.url.slice(0, 90)}`);
const text = await code.evaluate(
  "document.body ? document.body.innerText.replace(/\\s+/g,' ').slice(0,1500) : '(no body)'",
);
console.log(`BODY: ${text}`);
const testids = await code.evaluate(
  "JSON.stringify([...new Set([...document.querySelectorAll('[data-testid]')].map(e=>e.getAttribute('data-testid')))])",
);
console.log(`TESTIDS: ${testids}`);
const inputs = await code.evaluate(
  "JSON.stringify([...document.querySelectorAll('input')].map(e=>({name:e.name,ph:e.placeholder,tid:e.getAttribute('data-testid'),type:e.type,visible:!!(e.offsetWidth||e.offsetHeight)})))",
);
console.log(`INPUTS: ${inputs}`);
const buttons = await code.evaluate(
  "JSON.stringify([...document.querySelectorAll('button')].map(e=>({t:(e.innerText||'').trim().slice(0,30),tid:e.getAttribute('data-testid'),visible:!!(e.offsetWidth||e.offsetHeight)})))",
);
console.log(`BUTTONS: ${buttons}`);
code.close();
