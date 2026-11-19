/**
 * CORS.
 *
 * RELEASED (Step 9): this used to echo ANY request origin back in
 * `Access-Control-Allow-Origin`. Together with `verify_jwt = false` at the
 * gateway, that meant any website on the internet could call these functions
 * from a browser and read the responses — for `telegram-file` that included
 * fetching any attachment by its `fileId`.
 *
 * The allow-list below is deliberate and small.
 */

/**
 * Browser origins allowed to call these functions.
 *
 * Firebase Hosting serves the Flutter web build from the two `*.web.app` /
 * `*.firebaseapp.com` hostnames, and BOTH are kept: they are separate origins
 * to the browser and a user on one can be redirected to the other.
 *
 * `localhost` / `127.0.0.1` are kept because the Chrome test build runs on
 * http://localhost:<random port> and on http://127.0.0.1:<random port>. Any
 * port is allowed for loopback only.
 *
 * To add a real deployment later, add its exact origin here and redeploy. Do
 * NOT replace this list with a wildcard.
 */
const ALLOWED_ORIGINS = [
  'https://student-project-app-4827.web.app',
  'https://student-project-app-4827.firebaseapp.com',
  'https://nexcollageengineering.free.nf',
];

const LOOPBACK = /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

/**
 * Whether [origin] may call us.
 *
 * `null`/absent Origin is ALLOWED, and this is not an oversight: the Android
 * app's HTTP client sends no `Origin` header at all. Refusing header-less
 * requests would break every native call. It grants nothing, because the
 * functions still require a valid Firebase ID token in `Authorization`, which
 * a bare request does not have.
 */
export function isOriginAllowed(origin: string | null): boolean {
  if (origin === null || origin === undefined || origin === '') return true;
  if (LOOPBACK.test(origin)) return true;
  return ALLOWED_ORIGINS.includes(origin);
}

export const corsHeaders = (origin: string | null): Headers => {
  const allowed = isOriginAllowed(origin);
  const value = !allowed
    ? 'null'
    : (origin && origin !== '' ? origin : 'https://student-project-app-4827.web.app');

  const headers = new Headers({
    // Reflecting only an allow-listed origin (or 'null') means an unknown site
    // gets a response it is forbidden to read.
    'Access-Control-Allow-Origin': value,
    // Range lets a media element resume or seek; the bot token never reaches
    // the client, so the header is only forwarded by our own fetch.
    'Access-Control-Allow-Headers': 'Authorization, Content-Type, Cache-Control, Range, X-Content-Type-Options',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Content-Type, Accept-Ranges, Content-Disposition',
    'Access-Control-Max-Age': '86400',
    // Tells caches that the response body varies by Origin, so a shared CDN
    // cannot hand one origin's response to another.
    'Vary': 'Origin',
  });
  return headers;
};

export function handleCors(req: Request): Response | null {
  const origin = req.headers.get('origin');
  if (req.method === 'OPTIONS') {
    const headers = corsHeaders(origin);
    // A disallowed preflight is refused outright rather than answered with a
    // 'null' allow-origin, so the browser blocks it before any real request.
    if (!isOriginAllowed(origin)) {
      return new Response('Origin not allowed', { status: 403, headers });
    }
    return new Response(null, { status: 204, headers });
  }
  return null;
}