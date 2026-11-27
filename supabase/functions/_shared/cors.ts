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
const DEFAULT_ALLOWED_ORIGINS = [
  'https://student-project-app-4827.web.app',
  'https://student-project-app-4827.firebaseapp.com',
  'https://nexcollageengineering.free.nf',
  'https://astounding-rolypoly-2e8aa7.netlify.app',
  'https://project24student.free.je',
  'https://famous-moxie-4792b8.netlify.app',
  'https://project24.xo.je',
  'https://myapp-amber-one.vercel.app',
];

/**
 * Optional comma-separated extra origins from the ALLOWED_ORIGINS secret.
 * Example: "https://my-preview.netlify.app,https://staging.example.com"
 */
function extraOriginsFromEnv(): string[] {
  const raw = Deno.env.get('ALLOWED_ORIGINS') ?? '';
  return raw.split(',').map((s) => s.trim()).filter(Boolean);
}

function allowedOrigins(): string[] {
  return [...DEFAULT_ALLOWED_ORIGINS, ...extraOriginsFromEnv()];
}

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
  return allowedOrigins().includes(origin);
}

export const corsHeaders = (origin: string | null): Headers => {
  const allowed = isOriginAllowed(origin);
  // Echo the request Origin only when it is explicitly allowlisted.
  // For null/empty origin (native apps with no CORS), omit ACAO entirely.
  // Never emit the literal string 'null' — browsers treat that as a mismatch.
  const acaoValue = (allowed && origin) ? origin : null;

  const h: Record<string, string> = {
    'Access-Control-Allow-Headers':
      'authorization, x-client-info, apikey, content-type, cache-control, range',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Expose-Headers':
      'Content-Length, Content-Range, Content-Type, Accept-Ranges, Content-Disposition',
    'Access-Control-Max-Age': '86400',
    'Vary': 'Origin',
  };
  if (acaoValue !== null) h['Access-Control-Allow-Origin'] = acaoValue;
  return new Headers(h);
};

export function handleCors(req: Request): Response | null {
  const origin = req.headers.get('origin');
  if (req.method === 'OPTIONS') {
    // Always answer preflight with 204 + CORS headers. Disallowed origins get
    // no Access-Control-Allow-Origin, so the browser still blocks them.
    return new Response(null, { status: 204, headers: corsHeaders(origin) });
  }
  return null;
}