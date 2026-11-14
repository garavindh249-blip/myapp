// Prints the raw text returned by a Flutter VM service extension (default: the
// semantics tree dump). Handy for checking what labels the tree actually has.
//   node vm-dump.mjs <wsUri> [ext] [paramsJson]
const [wsUri, extArg, paramsArg] = process.argv.slice(2);
const ext = extArg || 'ext.flutter.debugDumpSemanticsTreeInTraversalOrder';
const extraParams = paramsArg ? JSON.parse(paramsArg) : {};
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
ws.addEventListener('open', async () => {
  const t0 = Date.now();
  const vm = await rpc('getVM');
  const iso = (vm.isolates || []).find((i) => i.name === 'main') ?? vm.isolates?.[0];
  const res = await rpc(ext, { isolateId: iso.id, ...extraParams });
  console.log(`ext=${ext} latencyMs=${Date.now() - t0}`);
  console.log(res?.data ?? JSON.stringify(res));
  ws.close();
});
ws.addEventListener('error', (e) => {
  console.error('ws error', e.message ?? e);
  process.exit(1);
});
