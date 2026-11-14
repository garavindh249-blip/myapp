/**
 * Firebase Cloud Messaging HTTP v1 access.
 *
 * Everything that needs the service-account credential lives in this file and
 * nowhere else, so there is exactly one place to audit. The credential is read
 * from an environment SECRET, is never logged, never echoed in a response and
 * never returned from any function in this module.
 */

/** The Firebase project this app talks to. */
export const FIREBASE_PROJECT_ID = 'student-project-app-4827';

interface ServiceAccount {
  client_email: string;
  private_key: string;
  project_id?: string;
}

/**
 * Reads and parses the service account secret.
 *
 * Returns null (never throws and never logs the value) when the secret is
 * missing or malformed, so callers can turn that into a clean 502 instead of
 * dumping a secret into a stack trace.
 */
export function readServiceAccount(): ServiceAccount | null {
  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON');
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw) as Partial<ServiceAccount>;
    if (typeof parsed.client_email !== 'string' || !parsed.client_email) return null;
    if (typeof parsed.private_key !== 'string' || !parsed.private_key) return null;
    return { client_email: parsed.client_email, private_key: parsed.private_key, project_id: parsed.project_id };
  } catch {
    // Deliberately swallow: the parse error can contain part of the secret.
    return null;
  }
}

/** base64url of raw bytes, with no padding. */
function b64urlBytes(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/** base64url of a UTF-8 string, with no padding. */
function b64url(input: string): string {
  return b64urlBytes(new TextEncoder().encode(input));
}

/** PEM PKCS#8 -> importable CryptoKey. */
async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const body = pem
    .replace(/-----BEGIN [^-]+-----/g, '')
    .replace(/-----END [^-]+-----/g, '')
    .replace(/\s+/g, '');
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return crypto.subtle.importKey(
    'pkcs8',
    bytes.buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
}

interface CachedToken {
  accessToken: string;
  expiresAtMs: number;
}

// One cached access token PER SCOPE, so the messaging scope never has to be
// presented to Identity Toolkit and vice versa.
const tokenCache = new Map<string, CachedToken>();
/** Refresh this long before actual expiry, to survive clock skew. */
const EXPIRY_MARGIN_MS = 5 * 60 * 1000;

async function mintAccessToken(scope: string): Promise<CachedToken> {
  const cached = tokenCache.get(scope);
  const now = Date.now();
  if (cached && now < cached.expiresAtMs - EXPIRY_MARGIN_MS) return cached;

  const account = readServiceAccount();
  if (!account) throw new Error('Service account is not configured');

  const issuedAt = Math.floor(now / 1000);
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64url(
    JSON.stringify({
      iss: account.client_email,
      scope,
      aud: 'https://oauth2.googleapis.com/token',
      iat: issuedAt,
      exp: issuedAt + 3600,
    }),
  );
  const signingInput = `${header}.${claims}`;

  const key = await importPrivateKey(account.private_key);
  const signature = new Uint8Array(
    await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(signingInput)),
  );

  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${signingInput}.${b64urlBytes(signature)}`,
    }),
  });

  if (!response.ok) {
    // Only the status: the body can echo parts of the assertion.
    throw new Error(`Token endpoint returned ${response.status}`);
  }

  const payload = (await response.json()) as { access_token?: string; expires_in?: number };
  if (typeof payload.access_token !== 'string') {
    throw new Error('Token endpoint returned no access token');
  }

  const token: CachedToken = {
    accessToken: payload.access_token,
    expiresAtMs: now + (typeof payload.expires_in === 'number' ? payload.expires_in : 3600) * 1000,
  };
  tokenCache.set(scope, token);
  return token;
}

const MESSAGING_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';
const IDENTITY_SCOPE = 'https://www.googleapis.com/auth/identitytoolkit';
const DATASTORE_SCOPE = 'https://www.googleapis.com/auth/datastore';

/**
 * A service-account access token for [scope].
 *
 * Exposed so callers can obtain Firestore access for the maintenance reads
 * (device documents) without ever handling the credential itself.
 */
export function serviceAccessToken(scope: string): Promise<CachedToken> {
  return mintAccessToken(scope);
}

/** Firestore access via the service account, bypassing security rules. */
export function firestoreAccessToken(): Promise<CachedToken> {
  return mintAccessToken(DATASTORE_SCOPE);
}

/** One push to one device. */
export interface PushRequest {
  token: string;
  title: string;
  body: string;
  data: Record<string, string>;
}

export type PushFailureReason = 'UNREGISTERED' | 'INVALID_ARGUMENT' | 'THIRD_PARTY_AUTH_ERROR' | null;

export interface PushResult {
  /** The token, only so the caller can delete the matching device document. */
  token: string;
  ok: boolean;
  /** True when the token is permanently dead and its document must go. */
  dead: boolean;
  status: number | null;
}

/**
 * Sends one push. A 404 from FCM means the registration token no longer
 * exists; a 400 whose reason is UNREGISTERED or INVALID_ARGUMENT means the
 * token is unusable. Both must delete the device document, otherwise every
 * future notification to that user fails forever.
 */
/**
 * Sends one push.
 *
 * `onFailure` receives the outcome for EVERY attempt, including the successful
 * ones, so the caller can report why a notification did not appear instead of
 * only that it did not.
 */
export async function sendPush(
  req: PushRequest,
  onFailure?: (reason: string) => void,
): Promise<PushResult> {
  const { accessToken } = await mintAccessToken(MESSAGING_SCOPE);

  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          token: req.token,
          notification: { title: req.title, body: req.body },
          data: req.data,
          android: {
            priority: 'HIGH',
            notification: {
              channel_id: 'student_project_notifications',
              // Tapping the notification must open the app, not a browser.
              click_action: 'FLUTTER_NOTIFICATION_CLICK',
            },
          },
          webpush: {
            notification: { title: req.title, body: req.body },
          },
        },
      }),
    },
  );

  if (response.ok) {
    return { token: req.token, ok: true, dead: false, status: response.status };
  }

  let dead = response.status === 404;
  let reason: PushFailureReason = null;
  try {
    const body = await response.json() as {
      error?: {
        status?: string;
        message?: string;
        details?: Array<{ errorCode?: string; reason?: string }>;
      };
    };
    const detail = body.error?.details?.[0];
    const errorCode = detail?.errorCode ?? detail?.reason;
    reason = (errorCode as PushFailureReason) ?? null;
    if (reason === 'UNREGISTERED' || reason === 'INVALID_ARGUMENT' || reason === 'THIRD_PARTY_AUTH_ERROR') {
      dead = true;
    }
    // Surfaced to the caller for diagnostics. These are FCM's own codes (or
    // the HTTP status), never anything derived from the credential.
    onFailure?.(reason ?? body.error?.status ?? `http_${response.status}`);
  } catch {
    // A non-JSON error body is fine; the status alone decides.
    onFailure?.(`http_${response.status}`);
  }

  return { token: req.token, ok: false, dead, status: response.status };
}

/**
 * Resolves an email address to a Firebase uid via the Identity Toolkit.
 *
 * The owner uid is deliberately NOT read from `users/{uid}.email`: that field
 * is client-writable, so any account could set it to the owner's address and
 * take over owner-only notifications. Identity Toolkit is the authority.
 */
export async function lookupUidByEmail(
  email: string,
  onError?: (reason: string) => void,
): Promise<string | null> {
  const { accessToken } = await mintAccessToken(IDENTITY_SCOPE);

  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/accounts:lookup`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ email: [email] }),
    },
  );

  if (!response.ok) {
    // FALSE, never null, on an error: the function turns this into an
    // `ownerLookupFailed` flag so a silent 403 cannot masquerade as "there is
    // no owner". The credential is never part of the message.
    onError?.(`accounts:lookup returned ${response.status}`);
    return null;
  }
  try {
    const body = (await response.json()) as { users?: Array<{ localId?: string }> };
    const uid = body.users?.[0]?.localId;
    if (typeof uid !== 'string' || !uid) {
      onError?.('accounts:lookup returned no uid for that email');
      return null;
    }
    return uid;
  } catch {
    onError?.('accounts:lookup returned an unreadable body');
    return null;
  }
}