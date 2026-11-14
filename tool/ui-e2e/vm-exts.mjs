// Lists the VM service extension RPCs registered by the running Flutter app.
const wsUri = process.argv[2];
if (!wsUri) {
  console.error('usage: node vm-exts.mjs <wsUri>');
  process.exit(2);
}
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
  const vm = await rpc('getVM');
  const iso = (vm.isolates || []).find((i) => i.name === 'main') ?? vm.isolates?.[0];
  const full = await rpc('getIsolate', { isolateId: iso.id });
  const exts = full.extensionRPCs || [];
  console.log(`isolate=${iso.id}`);
  for (const e of exts.sort()) console.log(e);
  ws.close();
});
ws.addEventListener('error', (e) => {
  console.error('ws error', e.message ?? e);
  process.exit(1);
});
