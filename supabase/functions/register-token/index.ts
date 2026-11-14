// register-token — stores a device FCM token against the calling Firebase user.
//
// Body: { token: string, platform: "android" | "web",
//         callerIdToken: string, action?: "unregister" }
//
// WHY NOT A CLIENT-SIDE INSERT:
// `fcm_tokens` has RLS enabled with NO policies, so the public key that ships in
// the app cannot read or write it. That is deliberate: this app has no Supabase
// user accounts, so an `auth.uid()` policy could never be scoped to the caller's
// real Firebase uid. This function closes that gap by verifying the caller's
// FIREBASE ID token and writing THAT uid's row, so a client can only ever write
// its own token.
//
// Anonymous "Skip login" accounts carry no `email` claim. They are accepted:
// `verifyFirebaseToken` only enforces email verification when an email is
// actually present.

import { handleCors, corsHeaders, isOriginAllowed } from '../_shared/cors.ts';
import { extractBearerToken, verifyFirebaseToken } from '../_shared/firebase-auth.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

/** Most recent tokens kept per user. A person with more devices than this is
 *  rare, and the cap stops the table growing forever. */
const MAX_TOKENS_PER_USER = 5;

function json(origin: string | null, body: Record<string, unknown>, status = 200): Response {
  const headers = corsHeaders(origin);
  headers.set('Content-Type', 'application/json');
  headers.set('Cache-Control', 'no-store');
  return new Response(JSON.stringify(body), { status, headers });
}

/**
 * True when a PostgREST error means the `fcm_tokens` TABLE does not exist.
 *
 * Postgres reports a missing relation as SQLSTATE 42P01. Reporting this as its
 * own reason, instead of a generic write failure, is the difference between
 * "run supabase/fcm_tokens.sql" and a dead end.
 */
function isMissingTable(error: { code?: string; message?: string } | null): boolean {
  if (!error) return false;
  return error.code === '42P01' ||
    error.code === 'PGRST205' ||
    /does not exist|relation .* does not exist/i.test(error.message ?? '');
}

/** service role: bypasses RLS, which is the only reason this can work at all. */
function admin() {
  return createClient(
    Deno.env.get('SUPABASE_URL') ?? '',
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
}

/**
 * Keeps only the MAX_TOKENS_PER_USER newest rows for this user.
 *
 * Ordered by `updated_at desc`, so the tokens dropped are the least recently
 * active devices rather than an arbitrary slice.
 */
async function trimOldTokens(supabase: ReturnType<typeof admin>, uid: string): Promise<number> {
  const { data, error } = await supabase
    .from('fcm_tokens')
    .select('token')
    .eq('user_id', uid)
    .order('updated_at', { ascending: false });

  // A read failure must never fail the registration that already succeeded.
  if (error || !data || data.length <= MAX_TOKENS_PER_USER) return 0;

  const stale = data.slice(MAX_TOKENS_PER_USER).map((row: { token: string }) => row.token);
  if (stale.length === 0) return 0;

  const { error: delError } = await supabase
    .from('fcm_tokens')
    .delete()
    .eq('user_id', uid)
    .in('token', stale);

  return delError ? 0 : stale.length;
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get('origin');
  const preflight = handleCors(req);
  if (preflight) return preflight;

  const headers = corsHeaders(origin);
  if (!isOriginAllowed(origin)) {
    return json(origin, { ok: false, reason: 'originNotAllowed' }, 403);
  }
  if (req.method !== 'POST') {
    return json(origin, { ok: false, reason: 'methodNotAllowed' }, 405);
  }

  let body: {
    token?: unknown;
    platform?: unknown;
    callerIdToken?: unknown;
    action?: unknown;
  };
  try {
    body = await req.json();
  } catch {
    return json(origin, { ok: false, reason: 'badInput' }, 400);
  }

  const token = typeof body.token === 'string' ? body.token.trim() : '';
  if (!token) return json(origin, { ok: false, reason: 'badInput' }, 400);
  // FCM registration tokens are long and never contain whitespace.
  if (token.length > 4096 || /\s/.test(token)) {
    return json(origin, { ok: false, reason: 'badInput' }, 400);
  }

  const platform = body.platform === 'web' ? 'web' : 'android';
  const action = body.action === 'unregister' ? 'unregister' : 'register';

  // The token may arrive in the body (this app's shape) or as a bearer header.
  const callerIdToken =
    (typeof body.callerIdToken === 'string' && body.callerIdToken) ||
    extractBearerToken(req) ||
    '';

  let uid: string;
  try {
    const caller = await verifyFirebaseToken(callerIdToken);
    uid = caller.uid;
  } catch {
    // No reason text: it can contain certificate material or a token fragment.
    return json(origin, { ok: false, reason: 'authFailed' }, 401);
  }

  const supabase = admin();

  try {
    if (action === 'unregister') {
      // Scoped to THIS uid, so one account can never delete another's token.
      const { error } = await supabase
        .from('fcm_tokens')
        .delete()
        .eq('user_id', uid)
        .eq('token', token);

      if (error) {
        if (isMissingTable(error)) {
          console.error('register-token: reason=tableMissing');
          return json(origin, { ok: false, reason: 'tableMissing' }, 200);
        }
        throw error;
      }
      // Status and reason only. Never the token, never the uid.
      console.log('register-token: unregistered reason=ok');
      return json(origin, { ok: true, reason: 'unregistered', tokens: 0 });
    }

    const { error } = await supabase.from('fcm_tokens').upsert(
      { user_id: uid, token, platform, updated_at: new Date().toISOString() },
      { onConflict: 'user_id,token' },
    );
    if (error) {
      // The table simply does not exist yet: say so plainly instead of
      // reporting a generic write failure.
      if (isMissingTable(error)) {
        console.error('register-token: reason=tableMissing');
        return json(origin, { ok: false, reason: 'tableMissing' }, 200);
      }
      throw error;
    }

    const trimmed = await trimOldTokens(supabase, uid);

    console.log(`register-token: stored reason=ok platform=${platform} trimmed=${trimmed}`);
    return json(origin, {
      ok: true,
      reason: 'registered',
      tokens: 1,
      trimmed,
    });
  } catch {
    // The error object can contain the row, so it is never logged.
    console.error('register-token: write failed');
    return json(origin, { ok: false, reason: 'writeFailed' }, 500);
  }
});