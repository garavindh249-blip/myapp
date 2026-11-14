interface FirebaseClaims {
  /**
   * The Firebase user id.
   *
   * IMPORTANT: the claim is named `sub` (mirrored as `user_id`), NOT `uid`.
   * Reading `claims.uid` yields undefined and makes every uid comparison fail,
   * which surfaces as a bogus "Forbidden: not your chat" for the owner of a
   * chat uploading into their own chat.
   */
  sub?: string;
  user_id?: string;
  email?: string;
  email_verified?: boolean;
  exp: number;
  aud: string;
  iss: string;
}

let cachedCerts: Record<string, string> | null = null;
let certsFetchedAt = 0;
const CERTS_TTL_MS = 6 * 60 * 60 * 1000; // 6 hours

/**
 * Extracts the SubjectPublicKeyInfo from an X.509 certificate, as base64 DER.
 *
 * `crypto.subtle.importKey('spki', ...)` wants a `SubjectPublicKeyInfo`, but
 * Google's x509 endpoint serves whole `Certificate` values. Feeding those
 * directly fails with
 *   "ASN.1 error: unexpected ASN.1 DER tag: expected OBJECT IDENTIFIER ..."
 * because a Certificate wraps the SPKI inside its tbsCertificate.
 *
 * Layout used here (RFC 5280, all DER):
 *   Certificate      ::= SEQUENCE { tbsCertificate, signatureAlgorithm, signature }
 *   TBSCertificate   ::= SEQUENCE { [0] version OPTIONAL, serialNumber, signature,
 *                                     issuer, validity, subject,
 *                                     subjectPublicKeyInfo, ... }
 * so subjectPublicKeyInfo is the 6th (index 5) or 7th (index 6) element of the
 * tbsCertificate, depending on whether the optional version is present.
 */
function spkiFromCertificateDer(der: Uint8Array): Uint8Array | null {
  const readLength = (buf: Uint8Array, offset: number): number => {
    const first = buf[offset + 1];
    if (first < 0x80) return first;
    const count = first & 0x7f;
    if (count === 0 || count > 4) return -1;
    let length = 0;
    for (let i = 0; i < count; i++) {
      length = length * 256 + buf[offset + 2 + i];
    }
    return length;
  };

  /** Returns the full TLV (tag+length+value) starting at [offset]. */
  const readTlv = (buf: Uint8Array, offset: number): Uint8Array | null => {
    if (offset + 2 > buf.length) return null;
    if (buf[offset] !== 0x30) return null; // expect SEQUENCE
    const length = readLength(buf, offset);
    if (length < 0) return null;
    const headerLength = buf[offset + 1] < 0x80 ? 2 : 2 + (buf[offset + 1] & 0x7f);
    const end = offset + headerLength + length;
    if (end > buf.length) return null;
    return buf.subarray(offset, end);
  };

  const certificate = readTlv(der, 0);
  if (!certificate) return null;

  const tbs = readTlv(certificate, certificate[1] < 0x80 ? 2 : 2 + (certificate[1] & 0x7f));
  if (!tbs) return null;

  // Walk the tbsCertificate elements, looking for the SPKI (a SEQUENCE whose
  // first inner element is the rsaEncryption / ecPublicKey AlgorithmIdentifier).
  let cursor = tbs[1] < 0x80 ? 2 : 2 + (tbs[1] & 0x7f);
  let elementIndex = 0;

  while (cursor < tbs.length) {
    const tag = tbs[cursor];
    const length = readLength(tbs, cursor);
    if (length < 0) return null;
    const headerLength: number = tbs[cursor + 1] < 0x80
      ? 2
      : 2 + (tbs[cursor + 1] & 0x7f);

    // version is [0] EXPLICIT, so it shifts the SPKI from index 5 to index 6.
    const isVersion = tag === 0xa0 && elementIndex === 0;

    if (!isVersion && tag === 0x30 && elementIndex >= 5 && elementIndex <= 6) {
      // SPKI ::= SEQUENCE { algorithm AlgorithmIdentifier, subjectPublicKey BIT STRING }
      // and AlgorithmIdentifier ::= SEQUENCE { algorithm OBJECT IDENTIFIER, ... }
      // so the check is: inner SEQUENCE, whose own first byte is an OID tag.
      const innerSequence = cursor + headerLength;
      const innerHeaderLength: number = tbs[innerSequence + 1] < 0x80
        ? 2
        : 2 + (tbs[innerSequence + 1] & 0x7f);
      const algorithmTag = tbs[innerSequence + innerHeaderLength];

      if (tbs[innerSequence] === 0x30 && algorithmTag === 0x06) {
        return tbs.subarray(cursor, cursor + headerLength + length);
      }
    }

    cursor += headerLength + length;
    elementIndex++;
  }

  return null;
}

/**
 * `kid -> base64 DER SubjectPublicKeyInfo` for Google's signing keys.
 *
 * Only the x509 endpoint is used: `oauth2/v3/certs` exposes a JWK (`n`/`e`),
 * not a certificate, and `oauth2/v1/certs` exposes the `Certificate` DER that
 * has to be unwrapped above.
 */
const CERT_SOURCES = [
  'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com',
  'https://www.googleapis.com/oauth2/v1/certs',
];

/** PEM -> certificate DER bytes. */
function pemToDer(pem: string): Uint8Array | null {
  const base64 = pem
    .replace(/-----BEGIN [^-]+-----/g, '')
    .replace(/-----END [^-]+-----/g, '')
    .replace(/\s+/g, '');
  if (base64.length === 0) return null;

  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary);
}

function normaliseCerts(payload: unknown): Record<string, string> {
  const map: Record<string, string> = {};
  if (payload === null || typeof payload !== 'object') return map;

  for (const [kid, value] of Object.entries(payload as Record<string, unknown>)) {
    if (typeof value !== 'string' || value.length === 0) continue;
    const der = pemToDer(value);
    if (!der) continue;
    const spki = spkiFromCertificateDer(der);
    if (spki) map[kid] = bytesToBase64(spki);
  }

  return map;
}

async function fetchGoogleCerts(): Promise<Record<string, string>> {
  const now = Date.now();
  if (cachedCerts && now - certsFetchedAt < CERTS_TTL_MS) {
    return cachedCerts;
  }

  let lastError = 'no certificate source responded';
  for (const url of CERT_SOURCES) {
    try {
      const resp = await fetch(url);
      if (!resp.ok) {
        lastError = `certificate source returned ${resp.status}`;
        continue;
      }
      const certs = normaliseCerts(await resp.json());
      if (Object.keys(certs).length === 0) {
        lastError = 'certificate source returned no keys';
        continue;
      }
      cachedCerts = certs;
      certsFetchedAt = now;
      return certs;
    } catch (err) {
      lastError = err instanceof Error ? err.message : 'fetch failed';
    }
  }

  throw new Error(`Failed to fetch Google certs: ${lastError}`);
}

/**
 * base64url -> ArrayBuffer.
 *
 * JWT segments are base64url: `+`/`/` become `-`/`_` and the trailing padding
 * is stripped. `atob` needs the padding restored, otherwise any segment whose
 * length is not a multiple of 4 throws "Failed to decode base64".
 */
function base64UrlToArrayBuffer(b64: string): ArrayBuffer {
  const binary = atob(toPaddedBase64(b64));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

function toPaddedBase64(b64: string): string {
  const normalised = b64.replace(/-/g, '+').replace(/_/g, '/');
  const remainder = normalised.length % 4;
  if (remainder === 0) return normalised;
  return normalised + '='.repeat(4 - remainder);
}

async function verifySignature(token: string, certs: Record<string, string>): Promise<FirebaseClaims> {
  const parts = token.split('.');
  if (parts.length !== 3) throw new Error('Invalid token format');
  const [headerB64, payloadB64, signatureB64] = parts;

  const header = JSON.parse(atob(toPaddedBase64(headerB64)));
  const kid = header.kid;
  if (!kid || !certs[kid]) throw new Error('Key not found');

  const key = await crypto.subtle.importKey(
    'spki',
    base64UrlToArrayBuffer(certs[kid]),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify']
  );

  const data = new TextEncoder().encode(`${headerB64}.${payloadB64}`);
  const signature = base64UrlToArrayBuffer(signatureB64);
  const valid = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, signature, data);
  if (!valid) throw new Error('Invalid signature');

  const claims = JSON.parse(atob(toPaddedBase64(payloadB64)));
  return claims as FirebaseClaims;
}

/** What every function needs to know about the caller. */
export interface Caller {
  uid: string;
  /** Empty string when the account has no email (anonymous / phone). */
  email: string;
  /** True only when the token actually carries a verified-email claim. */
  emailVerified: boolean;
}

export async function verifyFirebaseToken(idToken: string): Promise<Caller> {
  const certs = await fetchGoogleCerts();
  const claims = await verifySignature(idToken, certs);

  const now = Math.floor(Date.now() / 1000);
  if (claims.exp < now) throw new Error('Token expired');
  if (claims.iss !== 'https://securetoken.google.com/student-project-app-4827') throw new Error('Invalid issuer');
  if (claims.aud !== 'student-project-app-4827') throw new Error('Invalid audience');

  const uid = claims.sub ?? claims.user_id;
  if (!uid) throw new Error('Token is missing a user id');

  const email = typeof claims.email === 'string' ? claims.email : '';
  const emailVerified = claims.email_verified === true;

  // An anonymous (or phone) account has NO email_verified claim at all, so
  // requiring it unconditionally would reject every "Skip login" student.
  // Only enforce it when the token actually claims an email address.
  if (email && !emailVerified) throw new Error('Email not verified');

  return { uid, email, emailVerified };
}

/**
 * An account is the owner only when it has a non-empty email, that email is
 * verified, AND it is listed in OWNER_EMAILS. The non-empty check matters
 * because an anonymous caller carries email === '' and would otherwise match an
 * empty entry in a misconfigured secret.
 */
export function isOwnerCaller(caller: Caller): boolean {
  if (!caller.email || !caller.emailVerified) return false;
  return getOwnerEmails().includes(caller.email.toLowerCase());
}

/** OWNER_EMAILS as a normalised, de-duplicated, lower-cased list. */
export function getOwnerEmails(): string[] {
  const raw = Deno.env.get('OWNER_EMAILS') ?? '';
  const seen = new Set<string>();
  for (const part of raw.split(',')) {
    const email = part.trim().toLowerCase();
    if (email) seen.add(email);
  }
  return [...seen];
}

/**
 * OWNER_UIDS as a trimmed, de-duplicated list of Firebase UIDs.
 *
 * Added in Step 9 because resolving the owner by EMAIL needs the service
 * account to hold the Identity Toolkit scope, and when that call fails the
 * function cannot tell "no owner configured" from "lookup unavailable" — both
 * surfaced as the same silent `missing`, which is exactly how a working
 * student -> owner notification became an unexplained 404.
 *
 * A UID is the authoritative answer and needs no lookup at all, so this is
 * tried FIRST and `OWNER_EMAILS` is only the fallback.
 *
 * The uids are still never read from the `users` collection: that document is
 * client-writable, so `users/{uid}.email` could be forged. This secret is
 * server-side configuration, not client data.
 *
 * Values are never logged; only counts are reported.
 */
export function getOwnerUids(): string[] {
  const raw = Deno.env.get('OWNER_UIDS') ?? '';
  const seen = new Set<string>();
  for (const part of raw.split(',')) {
    const uid = part.trim();
    if (uid) seen.add(uid);
  }
  return [...seen];
}

export function extractBearerToken(req: Request): string | null {
  const auth = req.headers.get('authorization') ?? req.headers.get('Authorization');
  if (!auth) return null;
  const parts = auth.split(' ');
  if (parts.length !== 2 || parts[0].toLowerCase() !== 'bearer') return null;
  return parts[1];
}