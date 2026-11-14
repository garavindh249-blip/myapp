/**
 * Minimal Firestore REST client for the service account.
 *
 * The Flutter app is a Firestore client, so the natural place for purchase state
 * is Firestore. But purchases and orders must be UNREACHABLE from any client —
 * the Firestore rules deny every client write on both collections — so the only
 * writer is this module, acting with the service account.
 *
 * Why REST and not a Firestore SDK: the existing backend has no Firebase Admin
 * SDK dependency. `firebase-admin` is a Node package and these are Deno edge
 * functions. The alternative, a second datastore in Supabase Postgres, was
 * rejected: the app has no Supabase Auth, so every client read of a purchase
 * would need its own Edge Function proxy, and a second source of truth for
 * money is worse than a small amount of REST plumbing.
 *
 * The service account credential is only ever used to MINT a short-lived OAuth2
 * access token. It is never read from the request, never logged, and never
 * returned.
 */

import { firestoreAccessToken } from './fcm.ts';

const FIREBASE_PROJECT_ID = 'student-project-app-4827';

/**
 * The Firestore "resource name" root — every document name in a `:commit`
 * request must start with this. It is deliberately separate from [BASE]: the
 * document `name` field is a resource name, NOT a URL, so prepending the
 * `https://.../v1/` origin is rejected with
 * `Document name "..." lacks "projects" at index 0`.
 */
const DOC_ROOT = `projects/${FIREBASE_PROJECT_ID}/databases/(default)/documents`;

/** The request URL root, used for reads and the `:commit` endpoint. */
const BASE = `https://firestore.googleapis.com/v1/${DOC_ROOT}`;

/** A Firestore REST value, after encoding. */
type Encoded = Record<string, unknown>;

/**
 * A server-side counter increment.
 *
 * Wrapped in a tagged object so [encodeValue] can emit a Firestore
 * `integerValue` transform. The backend must not compute a new counter value by
 * reading the old one and adding — that races with any concurrent write. The
 * transform is applied atomically by Firestore.
 */
export function increment(by: number): { __increment: number } {
  if (!Number.isSafeInteger(by)) {
    throw new TypeError('increment() requires a safe integer');
  }
  return { __increment: by };
}

function isIncrement(value: unknown): value is { __increment: number } {
  return (
    typeof value === 'object' &&
    value !== null &&
    typeof (value as { __increment?: unknown }).__increment === 'number'
  );
}

/**
 * Encode a plain JS value into the Firestore REST representation.
 *
 * `Date` becomes a timestamp because that is what `FieldValue.serverTimestamp()`
 * produces on the client; mixing the two would make documents written by the
 * backend structurally different from documents written by the app.
 */
export function encodeValue(value: unknown): Encoded {
  if (value === null || value === undefined) return { nullValue: null };

  if (value instanceof Date) {
    return { timestampValue: value.toISOString() };
  }

  if (typeof value === 'string') return { stringValue: value };
  if (typeof value === 'boolean') return { booleanValue: value };
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) {
      throw new TypeError('Cannot encode a non-finite number to Firestore');
    }
    return { integerValue: String(value) };
  }

  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(encodeValue) } };
  }

  if (typeof value === 'object') {
    const fields: Record<string, Encoded> = {};
    for (const [key, entry] of Object.entries(value as Record<string, unknown>)) {
      if (entry === undefined) continue; // mirrors Dart's null-aware element
      fields[key] = encodeValue(entry);
    }
    return { mapValue: { fields } };
  }

  throw new TypeError(`Cannot encode value of type ${typeof value}`);
}

/** Inverse of [encodeValue]. */
export function decodeValue(value: any): unknown {
  if (value === null || value === undefined) return null;
  if ('nullValue' in value) return null;
  if ('stringValue' in value) return value.stringValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return value.doubleValue;
  if ('timestampValue' in value) return new Date(value.timestampValue);
  if ('arrayValue' in value) {
    return (value.arrayValue?.values ?? []).map(decodeValue);
  }
  if ('mapValue' in value) return decodeFields(value.mapValue);
  return null;
}

/** A Firestore document as returned by the REST API. */
export interface DocSnapshot {
  exists: boolean;
  /** Decoded document fields. Empty when the document does not exist. */
  data: Record<string, unknown>;
  /** Opaque version token, required as a compare-and-swap precondition. */
  updateTime?: string;
}

async function authHeaders(): Promise<Record<string, string>> {
  const { accessToken } = await firestoreAccessToken();
  return { Authorization: `Bearer ${accessToken}` };
}

function decodeFields(resource: any): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(resource?.fields ?? {})) {
    out[key] = decodeValue(value);
  }
  return out;
}

/**
 * Read a single document with the service account, bypassing security rules.
 *
 * A 404 is a normal outcome (the document may simply not exist yet) and is
 * reported as `exists: false`; every other failure throws, so a caller can never
 * mistake an outage for "no such order" and skip fulfilment.
 */
export async function getDoc(path: string): Promise<DocSnapshot> {
  const resp = await fetch(`${BASE}/${path}`, { headers: await authHeaders() });
  if (resp.status === 404) return { exists: false, data: {} };
  if (!resp.ok) {
    throw new Error(`Firestore get ${path} failed: ${resp.status}`);
  }
  const body = await resp.json();
  return {
    exists: true,
    data: decodeFields(body),
    updateTime: body.updateTime,
  };
}

/** A single write in a [commit] call. */
export interface CommitWrite {
  /** Document path, e.g. `purchases/student-a__p1`. */
  path: string;
  /** Decoded field map to merge. */
  fields: Record<string, unknown>;
  /**
   * Compare-and-swap guard. Without it, a commit is an unconditional overwrite
   * and two concurrent fulfilment callbacks could both "succeed".
   */
  preconditionUpdateTime?: string;
  /** Set false to allow creating the document as part of the commit. */
  createIfMissing?: boolean;
  /** 
   * Set true to merge without any precondition (allows create or update).
   * Use this when you don't care if the document exists or not.
   */
  mergeWithoutPrecondition?: boolean;
}

/**
 * Atomically apply a set of writes.
 *
 * Every write in one call succeeds or none does. Combined with
 * `preconditionUpdateTime` this gives genuine optimistic concurrency: two
 * simultaneous verification attempts for the same order cannot both pass,
 * because only one of them can hold the version token it read.
 */
export async function commit(writes: CommitWrite[]): Promise<void> {
  if (writes.length === 0) return;

  const body = {
    writes: writes.map((write) => {
      const fields: Record<string, Encoded> = {};
      const transforms: Array<{ fieldPath: string; increment: Encoded }> = [];

      for (const [key, value] of Object.entries(write.fields)) {
        if (value === undefined) continue;
        if (isIncrement(value)) {
          // A counter transform goes in `updateTransforms`, NOT `fields`.
          // Firestore applies it atomically against the stored value, so
          // concurrent increments cannot lose an update the way a read-modify-
          // write would.
          transforms.push({
            fieldPath: key,
            increment: { integerValue: String(value.__increment) },
          });
          continue;
        }
        fields[key] = encodeValue(value);
      }

      // The mask must cover transform paths too, otherwise the transform is
      // silently dropped.
      const fieldPaths = [...Object.keys(fields), ...transforms.map((t) => t.fieldPath)];

      // SHAPE IS LOAD-BEARING.
      //
      // In the Firestore `Write` message, `updateMask`, `updateTransforms` and
      // `currentDocument` are SIBLINGS of `update`, not fields of the
      // `Document`. Nesting them inside `update` is rejected with
      // `Invalid JSON payload received. Unknown name "updateMask" at
      // 'writes[0].update'` (HTTP 400 INVALID_ARGUMENT). That 400 used to be
      // misread as a lost create race, so the whole write silently no-opped.
      //
      // `update.name` is a resource name and must begin with `projects/...`, so
      // the bare [DOC_ROOT] is used — [BASE] carries the URL origin and is only
      // valid as a request URL.
      //
      // `updateTransforms` is a REPEATED FieldTransform, so it is a bare array,
      // NOT a `{ fieldTransforms: [...] }` wrapper.
      const encodedWrite: Record<string, unknown> = {
        update: {
          name: `${DOC_ROOT}/${write.path}`,
          fields,
        },
        // An empty field mask would replace the whole document. Deriving the
        // mask from the keys being written means an unrelated field can never
        // be clobbered by a stale copy.
        updateMask: { fieldPaths },
      };

      if (transforms.length > 0) {
        encodedWrite.updateTransforms = transforms;
      }

      // Omitting `currentDocument` entirely is what lets one write both create a
      // missing document and update an existing one.
      if (!write.mergeWithoutPrecondition) {
        encodedWrite.currentDocument = write.preconditionUpdateTime
          ? { updateTime: write.preconditionUpdateTime }
          : write.createIfMissing
            ? { exists: false }
            : { exists: true };
      }

      return encodedWrite;
    }),
  };

  const resp = await fetch(`${BASE}:commit`, {
    method: 'POST',
    headers: { ...(await authHeaders()), 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });

  if (!resp.ok) {
    // DISTINGUISH a lost race from a malformed request.
    //
    // Firestore reports a failed precondition as `FAILED_PRECONDITION` (or
    // `ABORTED`), and a create-only write that hit an existing document as HTTP
    // 409 ALREADY_EXISTS. Every other status — notably INVALID_ARGUMENT for a
    // malformed payload — is a genuine failure and must NOT be swallowed as a
    // retryable race; doing so is what hid the payload-shape bug above.
    //
    // Only `error.status` is read from the body: the body can echo document
    // field values, so it is never surfaced to a caller.
    const status = resp.status;
    let errorStatus = '';
    try {
      const parsed = JSON.parse(await resp.text());
      errorStatus = String(parsed?.error?.status ?? '');
    } catch {
      // Non-JSON error body; fall back to the HTTP status alone.
    }
    if (
      status === 409 ||
      status === 412 ||
      errorStatus === 'FAILED_PRECONDITION' ||
      errorStatus === 'ABORTED'
    ) {
      throw new PreconditionFailedError(
        `Firestore commit conflict (${status} ${errorStatus})`.trim(),
      );
    }
    throw new Error(`Firestore commit failed: ${status} ${errorStatus}`);
  }
}

/** Signals a lost compare-and-swap race. Callers re-read and retry. */
export class PreconditionFailedError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'PreconditionFailedError';
  }
}

/**
 * Deterministic purchase document id.
 *
 * One student can hold at most one purchase record per project, enforced by the
 * document id itself rather than by transactional bookkeeping. That is what
 * makes re-downloading free and makes a replayed fulfilment unable to create a
 * second unlock.
 */
export function purchaseDocId(studentUid: string, projectId: string): string {
  return `${studentUid}__${projectId}`;
}
