/**
 * Shared Admin SDK bootstrap for the operator scripts.
 *
 * CREDENTIALS — read this before running anything here.
 *
 * Two supported ways to authenticate, both of which keep the key OUT of this
 * repository and OFF this machine's disk where possible:
 *
 *   1. GOOGLE_APPLICATION_CREDENTIALS — point at a key file YOU already have
 *      on YOUR machine. Set it in your own terminal session only:
 *
 *        $env:GOOGLE_APPLICATION_CREDENTIALS = "C:\secure\sa-key.json"
 *
 *   2. Application Default Credentials (gcloud), which needs no key file:
 *
 *        gcloud auth application-default login
 *
 * NEVER copy a service-account JSON into this project folder, and never commit
 * one. This module reads the path/environment only; it never prints, logs or
 * echoes any credential material.
 */

import { existsSync } from 'node:fs';

/** The ONLY Firebase project these scripts may ever touch. */
export const PROJECT_ID = 'student-project-app-4827';

/**
 * Refuses to run against anything but the pinned project id.
 *
 * Without this, a typo in a `--project` flag could point an Admin SDK script at
 * a real production database and delete real users' data. The scripts take no
 * project argument at all; this constant is the single source of truth.
 */
export function assertProjectId(id) {
  if (id !== PROJECT_ID) {
    throw new Error(
      `Refusing to run: expected project "${PROJECT_ID}" but got "${id}". ` +
      'These scripts are pinned to one project on purpose.',
    );
  }
  return id;
}

/**
 * Reports which credential source will be used, WITHOUT revealing it.
 * Returns a short label only — never a path tail, never a key id.
 */
export function credentialMode() {
  const env = process.env.GOOGLE_APPLICATION_CREDENTIALS;
  if (env && existsSync(env)) return 'GOOGLE_APPLICATION_CREDENTIALS (local file)';
  if (env) return 'GOOGLE_APPLICATION_CREDENTIALS set but file NOT FOUND';
  return 'Application Default Credentials (gcloud)';
}

/** Loads firebase-admin lazily so a credential problem fails with a clear message. */
export async function loadAdmin() {
  let admin;
  try {
    admin = await import('firebase-admin');
  } catch {
    throw new Error(
      'firebase-admin is not installed. Run:  npm i -D firebase-admin',
    );
  }

  const credential = process.env.GOOGLE_APPLICATION_CREDENTIALS
    ? admin.credential.applicationDefault()
    : admin.credential.applicationDefault();

  return admin.initializeApp({ credential, projectId: PROJECT_ID });
}

/** True when the script may actually delete. Every script is dry-run without it. */
export function hasYesFlag(argv) {
  return argv.includes('--yes');
}

/** Shared banner so every run says loudly whether it will delete. */
export function printModeHeader(toolName, willDelete) {
  console.log('='.repeat(72));
  console.log(`${toolName}  —  project: ${PROJECT_ID}`);
  console.log(`credentials : ${credentialMode()}`);
  console.log(`MODE        : ${willDelete ? 'DELETE (--yes supplied)' : 'DRY RUN (read only)'}`);
  console.log('='.repeat(72));
}

/** Requires --yes, or exits with instructions. */
export function requireYes(argv, toolName) {
  if (hasYesFlag(argv)) return true;
  console.error(`\n${toolName}: no changes were made.`);
  console.error('Re-run with --yes to actually delete the listed documents.');
  process.exitCode = 1;
  return false;
}

/** Firestore limits writes to 500 per batch; 400 leaves headroom. */
export const BATCH_LIMIT = 400;

/** Deletes [docs] in batches and returns how many were removed. */
export async function deleteInBatches(db, docs) {
  let removed = 0;
  for (let i = 0; i < docs.length; i += BATCH_LIMIT) {
    const slice = docs.slice(i, i + BATCH_LIMIT);
    const batch = db.batch();
    for (const doc of slice) batch.delete(doc.ref);
    await batch.commit();
    removed += slice.length;
  }
  return removed;
}