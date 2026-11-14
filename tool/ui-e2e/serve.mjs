// Minimal static file server for the debug web bundle (build/web).
//
// Used only for local acceptance runs; it exists so the Flutter Web app can be
// reloaded freely by the browser without the single-session limitation of
// `flutter run -d web-server`.

import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..',
  '..',
  'build',
  'web',
);
const PORT = Number(process.env.PORT || 7357);

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.map': 'application/json; charset=utf-8',
  '.bin': 'application/octet-stream',
  '.txt': 'text/plain; charset=utf-8',
};

const server = http.createServer((req, res) => {
  const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
  let filePath = path.join(ROOT, urlPath === '/' ? 'index.html' : urlPath);

  // Never allow escaping the bundle root.
  if (!filePath.startsWith(ROOT)) {
    res.writeHead(403).end('forbidden');
    return;
  }

  fs.stat(filePath, (err, stat) => {
    if (err || stat.isDirectory()) {
      // SPA fallback (hash routing does not need it, but be forgiving).
      filePath = path.join(ROOT, 'index.html');
    }
    fs.readFile(filePath, (readErr, data) => {
      if (readErr) {
        res.writeHead(404).end('not found');
        return;
      }
      // NO Cross-Origin-Embedder-Policy / Cross-Origin-Opener-Policy here.
      //
      // An earlier version of this server set
      //   Cross-Origin-Embedder-Policy: credentialless
      //   Cross-Origin-Opener-Policy: same-origin
      // to make the bundle "isolated". COEP makes the browser REFUSE to embed
      // documents that do not opt in with a compatible
      // Cross-Origin-Resource-Policy header. Razorpay's checkout page
      // (https://api.razorpay.com/v1/checkout/public) does not, so its iframe
      // navigation failed with net::ERR_BLOCKED_BY_RESPONSE and the real
      // checkout never rendered — even though the <iframe> element existed, so
      // a shallow "is the overlay present?" check still passed.
      //
      // The real app (Flutter Web on `flutter run -d chrome` / hosting) serves
      // no such header, so the checkout works there. This server now matches
      // that; nothing here needs SharedArrayBuffer isolation.
      res.writeHead(200, {
        'Content-Type': MIME[path.extname(filePath).toLowerCase()] || 'application/octet-stream',
        'Cache-Control': 'no-cache',
      });
      res.end(data);
    });
  });
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`serving ${ROOT} at http://127.0.0.1:${PORT}`);
});
