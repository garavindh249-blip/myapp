# Implementation Plan

[Overview]

Goal: Complete the API key & secret storage audit of the Flutter marketplace app and produce a prioritized remediation plan that removes every credential exposure found, without rotating or deploying any secrets until the user explicitly approves.

Scope: The entire app at `c:\Users\Aravindh\Desktop\app\myapp\` — Flutter client (`lib/`), Firebase/Supabase configuration, Supabase Edge Functions (`supabase/functions/`), build/CI tooling (`tool/`, `web/`, `android/`), documentation (`*.md`, `docs/`), and test/e2e scripts.

High-level approach:
1. Finish silent investigation (already completed: all credential storage locations mapped).
2. Document every credential in an inventory table (variable names, file paths, client vs server, exposure risk, verification status) — never printing actual secret values.
3. Classify each finding by risk (Critical/High/Medium/Low).
4. Produce a prioritized remediation plan (remove hardcoded tokens from docs, rotate exposed Telegram bot token, add `.env.example`/gitignore coverage, etc.).
5. Hand off to the user for approval before any file is modified or any secret rotated/deployed.

Context: No `.env` files exist; Git is not initialized (no commit history to audit). All privileged credentials (Telegram bot token, Razorpay key secret, webhook secret, Firebase service account JSON, Supabase service role key) already live in the Supabase Edge Function secret store and are read via `Deno.env.get()` — they are NOT in source. The exposures are concentrated in documentation and a gitignored test-account file on disk.

[Types]

No Dart/TypeScript type-system changes are required for the audit itself. Remediation may introduce `SecretRef` / `MaskedSecret` marker types (optional, for future static analysis) — not part of this plan unless user approves. No new enums, interfaces, or data structures are required to remove the documented exposures.

[Files]

NEW FILES:
- `c:\Users\Aravindh\Desktop\app\myapp\docs/CREDENTIALS.md` (recommended) — operator-facing reference listing each secret name, where it is stored (Supabase secrets vs build-time `--dart-define`), who reads it, and rotation procedure. Contains NO secret values.

EXISTING FILES TO MODIFY:
- `c:\Users\Aravindh\Desktop\app\myapp\DEPLOYMENT_SUMMARY.md` — remove plaintext `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHANNEL_ID` values (lines 45-47, 99-100, 253-257); replace with masked placeholders and reference to Supabase secret store.
- `c:\Users\Aravindh\Desktop\app\myapp\INFINITE_LOADING_FIX.md` — remove plaintext `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHANNEL_ID` values (lines 66-67, 254-255); replace with masked placeholders.
- `c:\Users\Aravindh\Desktop\app\myapp\BUY_PAY_FLOW_FINAL_REPORT.md` — remove/mask the Razorpay test key id `rzp_test_TmzmcqpZUIfOm6` (lines 163, 217); keep only the variable name `RAZORPAY_KEY_ID`.
- `c:\Users\Aravindh\Desktop\app\myapp\ARCHIVE_UPLOAD_FIX_SUMMARY.md` — review for any secret references (none found so far; confirm).
- `c:\Users\Aravindh\Desktop\app\myapp\FIX_COMPLETE.md` — review for any secret references.

FILES TO DELETE OR MOVE: none required by audit. `.buytest-account.json` is a candidate for deletion after user confirms test tokens are no longer needed. It contains live Firebase ID token + refresh token; it is gitignored but present on disk.

CONFIGURATION UPDATES: none required to source. `.gitignore` already covers `*service-account*.json`, `*sa-key*.json`, `*firebase-adminsdk*.json`, `android/key.properties`, `node_modules`, `/supabase/.temp/`. Note: `.buytest-account.json` is NOT explicitly gitignored.

[Functions]

No source functions need modification for the audit. Remediation functions (documentation edits only):
- `sanitizeDoc(path)` — helper concept: replace any secret string in a doc with `<REDACTED>`.
- `verifyNoSecretsInDocs(path)` — grep docs for known secret patterns after edits.

[Classes]

No class changes required.

[Dependencies]

No new packages, version changes, or integration requirements.

[Testing]

- Run `Select-String` / `grep -R` across `lib/`, `supabase/`, `tool/`, `web/`, `android/`, `*.md` for the known exposed values (Telegram bot token prefix `8713411781`, channel id `-1003873904725`, Razorpay key `rzp_test_TmzmcqpZUIfOm6`, Firebase apiKey values `AIzaSy...`) to confirm removal from source/docs.
- Run `flutter analyze` and `flutter test` before and after doc edits (doc edits should not affect analysis, but confirm).
- Confirm `.buytest-account.json` handling decision with user (delete vs rotate tokens).
- Manual review that no secret value appears in the final report or in any modified file.

[Implementation Order]

1. Confirm with user: proceed with remediation? (approval gate — do not edit until approved).
2. Edit `DEPLOYMENT_SUMMARY.md`: mask Telegram bot token and channel ID values.
3. Edit `INFINITE_LOADING_FIX.md`: mask Telegram bot token and channel ID values.
4. Edit `BUY_PAY_FLOW_FINAL_REPORT.md`: mask Razorpay test key id.
5. Review `ARCHIVE_UPLOAD_FIX_SUMMARY.md`, `FIX_COMPLETE.md`, `TEST_RESULTS.md`, `FINAL_TEST_SUMMARY.md` for stray secret references; mask any found.
6. Decide on `.buytest-account.json` (delete or rotate tokens) per user choice.
7. Create `docs/CREDENTIALS.md` operator reference (no secret values).
8. Re-scan entire project for the known exposed values to confirm none remain in source/docs.
9. Present final audit report + remediation summary to user.

Note: This plan only covers documentation/source cleanup. Rotating the Telegram bot token (because it was committed to docs) and revoking `.buytest-account.json` tokens are separate operational decisions the user must make; this plan does not perform them.

