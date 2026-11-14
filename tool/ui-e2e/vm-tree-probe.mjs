// Polls the Flutter INSPECTOR widget-summary tree over the Dart VM service.
//
// WHY: on this slow emulator `uiautomator dump` waits for the UI to go idle, so
// it can take 3-8s and misses short-lived UI like a five-second SnackBar.
// `ext.flutter.debugDumpApp` is also slow (~5.5s) because it prints the entire
// widget tree as text. The inspector summary tree is JSON and answers in a few
// hundred milliseconds, and every node description includes Text content.
//
// USAGE:
//   node tool/ui-e2e/vm-tree-probe.mjs <wsUri> <needle|--sample> [durationSec] [intervalMs]
//
// Prints one line per presence CHANGE with a millisecond timestamp, then a
// summary of the longest PRESENT interval.

const [wsUri, needle, durationArg, intervalArg] = process.argv.slice(2);
if (!wsUri || !needle) {
  console.error(
    'usage: node vm-tree-probe.mjs <wsUri> <needle|--sample> [durationSec=30] [intervalMs=250]',
  );
  process.exit(2);
}
const durationMs = (Number(durationArg) || 30) * 1000;
const intervalMs = Number(intervalArg) || 250;
const sample = needle === '--sample';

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
ws.addEventListener('message', (e) => {
  const m = JSON.parse(e.data);
  if (m.id == null) return;
  const p = pending.get(m.id);
  if (!p) return;
  pending.delete(m.id);
  m.error ? p.reject(new Error(JSON.stringify(m.error))) : p.resolve(m.result);
});
ws.addEventListener('error', (e) => {
  console.error('ws error', e.message ?? e);
  process.exit(1);
});
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let isolateId = null;
let group = null;
let last = null;
let firstAt = null;
let presentSince = null;
let longest = 0;
let sawAny = false;
let latencies = [];

async function snapshot() {
  const t0 = Date.now();
  if (group) {
    try {
      await rpc('ext.flutter.inspector.disposeGroup', {
        isolateId,
        objectGroup: group,
      });
    } catch {}
  }
  group = 'probe-' + Date.now() + '-' + Math.floor(Math.random() * 1000);
  const res = await rpc('ext.flutter.inspector.getRootWidgetSummaryTree', {
    isolateId,
    objectGroup: group,
  });
  latencies.push(Date.now() - t0);
  // The extension returns { result: <tree object> }.
  return res?.result ?? res;
}

async function main() {
  await new Promise((resolve, reject) => {
    ws.addEventListener('open', resolve);
    ws.addEventListener('error', reject);
  });
  const vm = await rpc('getVM');
  const iso = (vm.isolates || []).find((i) => i.name === 'main') ?? vm.isolates?.[0];
  isolateId = iso.id;
  console.log(`isolate=${isolateId} needle="${needle}"`);

  if (sample) {
    const tree = await snapshot();
    console.log('--- raw (first 800) ---');
    console.log(JSON.stringify(tree).slice(0, 800));
    const found = [];
    const walk = (n) => {
      if (!n || typeof n !== 'object') return;
      if (typeof n.description === 'string') found.push(n.description);
      for (const c of n.children || []) walk(c);
    };
    walk(tree);
    console.log('--- descriptions ---');
    for (const d of found) console.log(d);
    console.log(`--- ${found.length} nodes; latency=${latencies[0]}ms ---`);
    ws.close();
    return;
  }

  const start = Date.now();
  const end = start + durationMs;
  while (Date.now() < end) {
    try {
      const json = JSON.stringify(await snapshot());
      const present = json.includes(needle);
      if (present) sawAny = true;
      if (firstAt == null) firstAt = Date.now();
      if (present !== last) {
        if (present) {
          presentSince = Date.now();
          console.log(`t=+${Date.now() - firstAt}ms PRESENT "${needle}"`);
        } else {
          if (presentSince != null) longest = Math.max(longest, Date.now() - presentSince);
          console.log(`t=+${Date.now() - firstAt}ms ABSENT`);
        }
        last = present;
      }
    } catch (e) {
      console.error('snapshot failed:', e.message);
    }
    await sleep(intervalMs);
  }
  if (presentSince != null) longest = Math.max(longest, Date.now() - presentSince);
  const avg = latencies.length
    ? Math.round(latencies.reduce((a, b) => a + b, 0) / latencies.length)
    : 0;
  console.log(
    `summary: polls=${latencies.length} avgLatencyMs=${avg} sawAny=${sawAny} longestPresentMs=${longest} (~${(longest / 1000).toFixed(1)}s)`,
  );
  ws.close();
}

main().catch((e) => {
  console.error('fatal:', e.message);
  process.exit(1);
});
