// Minimal Chrome DevTools Protocol client for the Android WebView.
//
// WHY NOT PLAYWRIGHT: `chromium.connectOverCDP` fails against an Android
// WebView ("Browser context management is not supported" — there is no
// Browser.setDownloadBehavior), so the checkout is driven with raw CDP instead.
// Node 22+ ships a global `WebSocket`, which is all this needs.
//
// The Razorpay checkout on the emulator runs in a WebView that is exposed by
//   adb forward tcp:9222 localabstract:webview_devtools_remote_<app-pid>
// so http://127.0.0.1:9222/json lists it as a page target.

const CDP_URL = process.env.CDP_URL || 'http://127.0.0.1:9222';

export async function listTargets() {
  const res = await fetch(`${CDP_URL}/json`);
  return res.json();
}

/** Opens a CDP session to the target whose URL matches [match]. */
export async function openTarget(match = /razorpay/i, { type = 'page' } = {}) {
  const targets = await listTargets();
  const target = targets.find((t) => t.type === type && match.test(t.url || ''));
  if (!target) {
    throw new Error(
      `No ${type} target matching ${match}. Targets: ` +
        JSON.stringify(targets.map((t) => ({ type: t.type, url: (t.url || '').slice(0, 80) }))),
    );
  }

  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.onopen = resolve;
    ws.onerror = (e) => reject(new Error(`CDP socket error: ${e.message || e.type}`));
  });

  let nextId = 0;
  const pending = new Map();
  ws.onmessage = (ev) => {
    let msg;
    try {
      msg = JSON.parse(ev.data);
    } catch {
      return;
    }
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject } = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) reject(new Error(`CDP ${msg.error.code}: ${msg.error.message}`));
      else resolve(msg.result);
    }
  };

  const send = (method, params = {}) =>
    new Promise((resolve, reject) => {
      const id = ++nextId;
      pending.set(id, { resolve, reject });
      ws.send(JSON.stringify({ id, method, params }));
    });

  await send('Runtime.enable');

  /** Evaluates an expression in the page and returns its value. */
  const evaluate = async (expression) => {
    const result = await send('Runtime.evaluate', {
      expression,
      returnByValue: true,
      awaitPromise: true,
      userGesture: true,
    });
    if (result.exceptionDetails) {
      throw new Error(
        `Page exception: ${result.exceptionDetails.exception?.description || result.exceptionDetails.text}`,
      );
    }
    return result.result?.value;
  };

  return {
    url: target.url,
    target,
    evaluate,
    send,
    close: () => ws.close(),
  };
}
