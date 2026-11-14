// Polls the Flutter widget tree over the Dart VM service for a text label.
//
// WHY: `uiautomator dump` waits for the UI to be idle, so it is far too slow and
// flaky to observe a five-second SnackBar on a slow emulator (it can retry for
// >8s during the entrance animation and miss the window entirely). The VM
// service answers in well under a second and never waits for idle.
//
// USAGE:
//   node tool/ui-e2e/vm-probe.mjs <wsUri> <needle> [durationSec] [intervalMs]
//
// <wsUri> is the Dart VM Service websocket, e.g.
//   ws://127.0.0.1:51798/YVaU8H-Gmcw=/ws
//
// It prints one line per state CHANGE, with a millisecond timestamp relative to
// the first successful poll, then a summary of the longest PRESENT interval.

const [wsUri, needle, durationArg, intervalArg, extArg] = process.argv.slice(2);
if (!wsUri || !needle) {
  console.error(
    'usage: node vm-probe.mjs <wsUri> <needle> [durationSec=30] [intervalMs=250] [ext]',
  );
  process.exit(2);
}
const durationMs = (Number(durationArg) || 30) * 1000;
const intervalMs = Number(intervalArg) || 250;
// debugDumpApp walks the whole widget tree; the semantics tree is far smaller.
const ext = extArg || 'ext.flutter.debugDumpSemanticsTreeInTraversalOrder';

const ws = new WebSocket(wsUri);
let nextId = 1;
const pending = new Map();

function rpc(method, params = {}) {
  const id = nextId++;
  return new Promise((resolve, reject) => {
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ jsonrpc: '2.0', id, method, params }));
  });
}

ws.addEventListener('message', (event) => {
  let msg;
  try {
    msg = JSON.parse(event.data);
  } catch {
    return;
  }
  if (msg.id == null) return;
  const entry = pending.get(msg.id);
  if (!entry) return;
  pending.delete(msg.id);
  if (msg.error) entry.reject(new Error(JSON.stringify(msg.error)));
  else entry.resolve(msg.result);
});

ws.addEventListener('error', (e) => {
  console.error('ws error', e.message ?? e);
  process.exit(1);
});

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let isolateId = null;
let last = null;
let firstPollAt = null;
let presentSince = null;
let longest = 0;
let sawAny = false;

async function poll() {
  const res = await rpc(ext, { isolateId });
  const data = res?.data ?? '';
  const present = data.includes(needle);
  if (present) sawAny = true;
  const t = Date.now() - firstPollAt;
  if (firstPollAt == null) firstPollAt = Date.now();
  if (present !== last) {
    if (present) {
      presentSince = Date.now();
      console.log(`t=+${Date.now() - firstPollAt}ms PRESENT "${needle}"`);
    } else {
      if (presentSince != null) {
        const held = Date.now() - presentSince;
        if (held > longest) longest = held;
      }
      console.log(`t=+${Date.now() - firstPollAt}ms ABSENT`);
    }
    last = present;
  }
}

async function main() {
  await new Promise((resolve, reject) => {
    ws.addEventListener('open', resolve);
    ws.addEventListener('error', reject);
  });
  const vm = await rpc('getVM');
  const iso = (vm.isolates || []).find((i) => i.name === 'main') ?? vm.isolates?.[0];
  if (!iso) throw new Error('no isolate found');
  isolateId = iso.id;
  console.log(`isolate=${isolateId} needle="${needle}"`);

  const end = Date.now() + durationMs;
  while (Date.now() < end) {
    try {
      await poll();
    } catch (e) {
      console.error('poll failed:', e.message);
    }
    await sleep(intervalMs);
  }
  if (presentSince != null) {
    const held = Date.now() - presentSince;
    if (held > longest) longest = held;
  }
  console.log(
    `summary: sawAny=${sawAny} longestPresentMs=${longest} (present shown ~${(longest / 1000).toFixed(1)}s)`,
  );
  ws.close();
}

main().catch((e) => {
  console.error('fatal:', e.message);
  process.exit(1);
});
