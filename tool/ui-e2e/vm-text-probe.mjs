// Reads visible Text values by EVALUATING a traversal inside the running app,
// via the Dart VM service.
//
// WHY THIS EXISTS: on this slow emulator neither `uiautomator dump` (waits for
// the UI to go idle; 3-11s, and retries during animation) nor
// `ext.flutter.debugDumpApp` (~5.5s for the whole tree text) is fast enough to
// observe a four-to-five-second SnackBar. `evaluate` runs in the app's own
// isolate and returns in ~40ms.
//
// IMPORTANT: the VM service TRUNCATES `valueAsString` at 128 characters
// (it reports `valueAsStringIsTruncated: true`), so a naive "return every Text
// joined" query silently loses everything past the first few widgets — which is
// exactly what made an on-screen SnackBar look absent. The needle is therefore
// embedded into the Dart expression and filtering happens INSIDE the app, so the
// result is tiny and never truncated.
//
// USAGE:
//   node tool/ui-e2e/vm-text-probe.mjs <wsUri> <libSubstring> <watchCsv> [durationSec] [intervalMs]
//     watchCsv   comma-separated substrings to watch for, e.g. "cancel,Saved as"
//                May also carry flags (comma-separated, same field):
//                  --count     report how many Text widgets are reachable at all
//                  --snackbar  count SnackBar WIDGETS (0/1/2...), not their text
//                  --every     print every poll instead of only on change
//                  --snackbar,--every  is the precise "is it stacked?" + lifetime probe
//
// It prints one line per presence CHANGE with a millisecond timestamp, then a
// summary including the longest PRESENT interval.

const [wsUri, libSubstr, watchCsv, durationArg, intervalArg] = process.argv.slice(2);
if (!wsUri || !libSubstr || !watchCsv) {
  console.error(
    'usage: node vm-text-probe.mjs <wsUri> <libSubstring> <watchCsv> [durationSec=30] [intervalMs=200]',
  );
  process.exit(2);
}
const durationMs = (Number(durationArg) || 30) * 1000;
const intervalMs = Number(intervalArg) || 200;
const watch = watchCsv
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);
const dartEscape = (s) => s.replace(/\\/g, '\\\\').replace(/'/g, "\\'");

const flags = watch.filter((w) => w.startsWith('--'));
const terms = watch.filter((w) => !w.startsWith('--'));
const countMode = flags.includes('--count');
const everyMode = flags.includes('--every');
const typeFlag = flags.find((w) => w.startsWith('--type='));
const snackposMode = flags.includes('--snackpos');

// "count + on-screen bounds" for every SnackBar. `N@x1,y1-x2,y2;...` — the
// count alone cannot say whether two SnackBars are two VIEWS the student would
// see stacked or one view mirrored into two mounted Scaffolds; identical
// bounds mean they sit exactly on top of each other.
const snackposExpr =
  '(() { var out = <String>[]; void v(Element e) { var w = e.widget; ' +
  'if (w is SnackBar) { var b = "-"; var ro = e.renderObject; ' +
  'if (ro is RenderBox && ro.attached) { try { ' +
  'var tl = ro.localToGlobal(Offset.zero); var s = ro.size; ' +
  "b = '${tl.dx.toInt()},${tl.dy.toInt()}-' + '${(tl.dx + s.width).toInt()},${(tl.dy + s.height).toInt()}';" +
  ' } catch (err) { b = "x"; } } ' +
  // Route flags tell "covered" from "visible": a SnackBar whose route is not
  // current lives under the opaque top route, so the student never sees it.
  'var f = "?"; try { var mr = ModalRoute.of(e); ' +
  'if (mr != null) { f = (mr.isCurrent ? "C" : "-") + (mr.isActive ? "A" : "-") + (mr.isFirst ? "F" : "-"); } else { f = "n"; } ' +
  '} catch (err) { f = "e"; } out.add(b + ":" + f); } e.visitChildren(v); } ' +
  'var r = WidgetsBinding.instance.rootElement; if (r != null) { r.visitChildren(v); } ' +
  "return '${out.length}@' + out.join(';'); })()";

// A "numeric" mode counts widgets of one runtime type instead of matching text.
const typeName = typeFlag
  ? typeFlag.slice('--type='.length)
  : flags.includes('--snackbar')
    ? 'SnackBar'
    : countMode
      ? 'Text'
      : null;

const typeExpr =
  '(() { var n = 0; void v(Element e) { var w = e.widget; ' +
  `if (w.runtimeType.toString() == '${dartEscape(typeName ?? '')}') { n++; } e.visitChildren(v); } ` +
  'var r = WidgetsBinding.instance.rootElement; if (r != null) { r.visitChildren(v); } ' +
  'return n.toString(); })()';

const expr = snackposMode
  ? snackposExpr
  : typeName
    ? typeExpr
    : // Filtering happens INSIDE the app so the (128-char truncated) result stays tiny.
    '(() { var out = <String>[]; void v(Element e) { var w = e.widget; ' +
    'if (w is Text && w.data != null) { var d = w.data!; ' +
    `if (${terms.map((w) => `d.contains('${dartEscape(w)}')`).join(' || ')}) { out.add(d); }` +
    " } e.visitChildren(v); } var r = WidgetsBinding.instance.rootElement; " +
    "if (r != null) { r.visitChildren(v); } return out.join(' || '); })()";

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
let libraryId = null;
let last = null;
let firstAt = null;
let presentSince = null;
let longest = 0;
let latencies = [];

async function snapshot() {
  const t0 = Date.now();
  const res = await rpc('evaluate', {
    isolateId,
    targetId: libraryId,
    expression: expr,
  });
  latencies.push(Date.now() - t0);
  if (res?.type === 'Error' || res?.kind === 'Error') {
    throw new Error(res.message ?? JSON.stringify(res));
  }
  if (res?.valueAsStringIsTruncated) {
    console.error('warning: result truncated by the VM service');
  }
  const value =
    res?.valueAsString ?? (res?.value == null ? '' : JSON.stringify(res.value));
  return String(value).replace(/^"|"$/g, '');
}

async function main() {
  await new Promise((resolve, reject) => {
    ws.addEventListener('open', resolve);
    ws.addEventListener('error', reject);
  });
  const vm = await rpc('getVM');
  const iso = (vm.isolates || []).find((i) => i.name === 'main') ?? vm.isolates?.[0];
  isolateId = iso.id;
  const full = await rpc('getIsolate', { isolateId });
  const lib = (full.libraries || []).find((l) => (l.uri || '').includes(libSubstr));
  if (!lib) {
    console.error('no library matching', libSubstr);
    process.exit(1);
  }
  libraryId = lib.id;
  console.log(`isolate=${isolateId} library=${lib.uri}`);

  const end = Date.now() + durationMs;
  while (Date.now() < end) {
    try {
      const text = await snapshot();
      if (firstAt == null) firstAt = Date.now();
      const t = Date.now() - firstAt;
      if (snackposMode) {
        // text is `N@x1,y1-x2,y2;x1,y1-x2,y2` — count plus each SnackBar's box.
        const at = text.indexOf('@');
        const n = Number(at >= 0 ? text.slice(0, at) : text) || 0;
        const boxes = at >= 0 ? text.slice(at + 1) : '';
        const distinct = boxes ? new Set(boxes.split(';')).size : 0;
        const sig = `SnackBar=${n} distinctBoxes=${distinct} ${boxes}`;
        if (everyMode || sig !== last) {
          if (n > 0) presentSince = presentSince ?? Date.now();
          else if (presentSince != null) {
            longest = Math.max(longest, Date.now() - presentSince);
            presentSince = null;
          }
          last = sig;
          console.log(`t=+${t}ms ${sig}`);
        }
      } else if (typeName) {
        const n = Number(text) || 0;
        const sig = `${typeName}=` + n;
        if (everyMode || sig !== last) {
          if (n > 0) presentSince = presentSince ?? Date.now();
          else if (presentSince != null) {
            longest = Math.max(longest, Date.now() - presentSince);
            presentSince = null;
          }
          last = sig;
          console.log(`t=+${t}ms ${sig}`);
        }
      } else if (countMode) {
        console.log(`Text widgets reachable: ${text}`);
      } else {
        const present = text.length > 0;
        const sig = text;
        if (everyMode || sig !== last) {
          if (present) presentSince = presentSince ?? Date.now();
          else if (presentSince != null) {
            longest = Math.max(longest, Date.now() - presentSince);
            presentSince = null;
          }
          last = sig;
          console.log(
            `t=+${t}ms ${present ? 'PRESENT [' + sig + ']' : 'ABSENT'}`,
          );
        }
      }
    } catch (e) {
      console.error('evaluate failed:', e.message);
    }
    await sleep(intervalMs);
  }
  if (presentSince != null) longest = Math.max(longest, Date.now() - presentSince);
  const avg = latencies.length
    ? Math.round(latencies.reduce((a, b) => a + b, 0) / latencies.length)
    : 0;
  console.log(
    `summary: polls=${latencies.length} avgLatencyMs=${avg} longestPresentMs=${longest} (~${(longest / 1000).toFixed(1)}s)`,
  );
  ws.close();
}

main().catch((e) => {
  console.error('fatal:', e.message);
  process.exit(1);
});
