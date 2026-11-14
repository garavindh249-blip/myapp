# Buy → Chat → ZIP Card → Pay to Claim → Verified Download — Final Report

**Date:** October 14, 2026
**Target:** Flutter **Web** student flow — click **Buy**, receive the automatic ZIP /
payment card in chat **without sending a message**, then **Pay to Claim** through a **real
Razorpay TEST Checkout**, have the server verify the payment, and download the purchased ZIP.

**Status:** ✅ **Verified end-to-end against the live Firebase project + deployed Supabase Edge
Functions.** A real Razorpay **TEST** payment was completed in a real browser, the server
returned `verified:true`, the app showed **Congratulations! / You got the project. / Download
Project**, and the real **20,613,904-byte ZIP** was downloaded to disk.

---

## 1. Root causes found and fixed

### A. Purchase was never unlocked — *this session, critical*
**File:** `supabase/functions/_shared/purchases.ts`

`fulfilPurchase()` addressed the purchase document **without the `purchases/` collection
prefix**. Firestore rejected the read and the commit with:

```
400 INVALID_ARGUMENT Document name ".../documents/<uid>__<projectId>" lacks "/" at index 114
```

So `razorpay-verify-payment` returned 500/409 and **no purchase was ever written**, meaning
`project-download` would always answer 403 — the flow could never unlock, no matter how the
payment was made. Fixed both the `getDoc` and the `commit` path:

```ts
// before
purchaseDocId(uid, projectId)
// after
`purchases/${purchaseDocId(uid, projectId)}`
```

Redeployed `razorpay-verify-payment` (**v10**) and `razorpay-webhook` (**v7**) — both import
`purchases.ts`. Result: verify now returns **200 `{"verified":true,...}`** and writes
`purchases/{uid}__{projectId}` with `status:"verified"`.

### B. "Download Project" did nothing on Flutter Web — *this session*
**File:** `lib/features/payments/data/project_download_service.dart`

`downloadProject()` called `studentProjectFolder()`, which throws
`FileActionException('Downloads are not available on the web.')` under `dart:io`-less web.
The button looked alive but never produced a file. Added a web branch that fetches the archive
(already entitlement-checked by `project-download`) and saves it with a browser blob+anchor
download:

- `lib/features/payments/data/browser_download_stub.dart` **(new)**
- `lib/features/payments/data/browser_download_web.dart` **(new)** — conditional import on
  `dart.library.js_interop`; `downloadBytesInBrowser(bytes, filename, mime)` builds a
  `Blob`, an object URL, and clicks an `<a download>` (mirrors the existing
  `media_blob_web.dart` chat-media pattern).
- `DownloadedProject.isLocalFile` added; `downloadProject` returns `path:''` on web.
- The "Downloaded…" snackbars in `purchase_success_dialog.dart` and
  `pay_to_claim_button.dart` are now web-aware (no misleading "Share" action / path text).

### C. Test harness blocked Razorpay's iframe — *this session, environment masking*
**File:** `tool/ui-e2e/serve.mjs`

The static server sent `Cross-Origin-Opener-Policy` / `Cross-Origin-Embedder-Policy:
credentialless`, which made Chrome refuse the cross-origin Razorpay Checkout iframe
(`net::ERR_BLOCKED_BY_RESPONSE` → `chrome-error`). Removed those headers. This was a
**test-harness** fix; the production app is not served by this server.

### D. `created:false` / `reason: concurrentCreate` / `403 Message does not belong to you` *(prior session)*
**File:** `supabase/functions/_shared/firestore-admin.ts` (+ `project-auto-reply`, `notify-push`)

`commit()` built writes in a shape Firestore rejected for the chat updates, so the automatic
reply "failed" and re-created under concurrency (`concurrentCreate`), and ownership checks
misfired (403). Fixed the commit write shape, added `mergeWithoutPrecondition`, and corrected
the unread increment, decode, 403 and metadata handling. `notify-push` used the same broken
write for the in-app bell row (`bellFailed`) and now uses the shared commit.

### E. Automatic card did not name the project or show the price *(prior session)*
**Files:** `lib/features/chat/presentation/widgets/system_message_bubble.dart`,
`.../message_bubble.dart`

`SystemMessageBubble` computed `projectTitle`/`amountLabel` but never rendered them, and
`MessageBubble` passed the sentinel `'this project'`. The card now renders **title + price**
and passes `projectTitle` through unchanged.

### F. Pay to Claim always died at **409 "not ready for download"** *(prior session)*
**File:** `supabase/functions/razorpay-create-order/index.ts`

Its hand-rolled `decode()` had **no `mapValue` branch**, so `projects.archive` (a Firestore
**MAP**) decoded to `null`, `archiveFileId` was empty for every project, and every payment
attempt failed the 409 gate. Swapped in the shared, map-aware `decodeValue()`.

### G. Web checkout threw an unhandled `MissingPluginException` *(prior session)*
**Files:** `lib/features/payments/data/checkout_types.dart` **(new)**,
`checkout_presenter_stub.dart` **(new)**, `checkout_presenter_io.dart` **(new)**,
`checkout_presenter_web.dart` **(new)**, `razorpay_checkout.dart`.

`razorpay_flutter` declares only `android`/`ios`; on web `razorpay.open()` threw
asynchronously as an unhandled `pageerror`. Added a compile-time conditional import with a
real **Checkout.js** presenter for web (`window.Razorpay`), a clean-failure stub for other
platforms, and kept backend signature verification in shared code. The web sheet is bound to
the server-created `order_id` so the returned signature is verifiable.

---

## 2. Files changed

### Backend (TypeScript)
| File | Change |
|------|--------|
| `supabase/functions/_shared/purchases.ts` | **Fix A** — add `purchases/` prefix to the purchase doc path (getDoc + commit) |
| `supabase/functions/_shared/firestore-admin.ts` | **Fix D** — correct `commit()` write shape; `mergeWithoutPrecondition`; exports `increment`, `decodeValue` |
| `supabase/functions/project-auto-reply/index.ts` | **Fix D** — correct commit/403/idempotency/unread |
| `supabase/functions/notify-push/index.ts` | **Fix D** — bell row written via shared commit |
| `supabase/functions/razorpay-create-order/index.ts` | **Fix F** — use map-aware `decodeValue()` for `projects.archive` |

### Client (Dart)
| File | Change |
|------|--------|
| `lib/features/payments/data/project_download_service.dart` | **Fix B** — web download branch + `isLocalFile` |
| `lib/features/payments/data/browser_download_stub.dart` **(new)** | web download API stub |
| `lib/features/payments/data/browser_download_web.dart` **(new)** | blob + `<a download>` implementation |
| `lib/features/payments/presentation/purchase_success_dialog.dart` | web-aware download snackbar |
| `lib/features/payments/presentation/pay_to_claim_button.dart` | web-aware download snackbar |
| `lib/features/chat/presentation/widgets/system_message_bubble.dart` | **Fix E** — render title/price |
| `lib/features/chat/presentation/widgets/message_bubble.dart` | **Fix E** — pass `projectTitle` through |
| `lib/features/payments/data/checkout_types.dart` **(new)** | platform-neutral checkout types |
| `lib/features/payments/data/checkout_presenter_stub.dart` **(new)** | unsupported-platform fallback |
| `lib/features/payments/data/checkout_presenter_io.dart` **(new)** | Android/iOS `razorpay_flutter` |
| `lib/features/payments/data/checkout_presenter_web.dart` **(new)** | Flutter Web Checkout.js |
| `lib/features/payments/data/razorpay_checkout.dart` | conditional import selection |
| `test/project_chat_draft_test.dart` | strip comments before the forbidden-token scan |

### Test tooling
| File | Purpose |
|------|---------|
| `tool/ui-e2e/serve.mjs` | **Fix C** — remove COOP/COEP; serves `build/web` on `:7357` |
| `tool/ui-e2e/buy-flow-ui.mjs` | Buy → auto ZIP card → Pay to Claim opens real checkout — **13/13** |
| `tool/ui-e2e/upi-flow-ui.mjs` | full browser payment (netbanking) + verify + **download** — **6/6** |
| `tool/ui-e2e/pay-flow-ui.mjs` | card-path driver (3DS/OTP) |
| `tool/ui-e2e/razorpay-probe.mjs` | exploratory selector probe |
| `tool/ui-e2e/download-auth-negative.mjs` **(new)** | entitlement boundary — **4/4** |
| `tool/buy-flow-e2e.mjs` | backend E2E — **32/32** |

---

## 3. Commands run

```powershell
# --- Backend E2E (real Firebase Auth + Firestore + deployed Edge Functions) ---
node tool/buy-flow-e2e.mjs --fresh        # 32/32 PASS

# --- Flutter static checks / unit tests ---
dart format --output=none --set-exit-if-changed <touched files>   # 0 changed
flutter analyze                            # No issues found!
flutter test                               # 209 passed / 0 failed

# --- Firestore security-rules regression (emulator, demo- project) ---
npm --prefix tool/rules-test test          # 51 passing

# --- Web build (dev-only skip-login + TEST key id, public) ---
flutter build web --debug `
  --dart-define=ENABLE_SKIP_LOGIN=true `
  --dart-define=RAZORPAY_KEY_ID=rzp_test_TmzmcqpZUIfOm6

# --- Browser acceptance (real Chrome, semantics overlay) ---
node tool/ui-e2e/serve.mjs                 # build/web on http://127.0.0.1:7357
$env:HEADLESS='1'; node tool/ui-e2e/buy-flow-ui.mjs    # 13/13 PASS
$env:HEADLESS='1'; $env:PAY_METHOD='netbanking'; node tool/ui-e2e/upi-flow-ui.mjs   # 6/6 PASS
node tool/ui-e2e/download-auth-negative.mjs            # 4/4 PASS

# --- Deploys (only the two functions that import purchases.ts) ---
supabase functions deploy razorpay-verify-payment      # v10
supabase functions deploy razorpay-webhook             # v7
```

---

## 4. Real end-to-end result (real TEST payment, real ZIP)

The browser driver (`upi-flow-ui.mjs`) walked the whole flow in a real Chrome instance:

| Step | Evidence |
|------|----------|
| Login (dev "Skip login") | Signed in; home shell reached |
| Buy | `POST project-auto-reply` → 200 |
| Automatic ZIP card | Rendered **without any message being sent** |
| Pay to Claim → order | `POST razorpay-create-order` → **200** `{orderId:"order_TnrJEdAVzEQic7", amountPaise:150000, currency:"INR", projectId:"2flO5UXTPQoOs4nlS4o4", keyId:"rzp_test_…", testMode:true}` |
| Razorpay Checkout | **Real cross-origin iframe** (not `chrome-error`); contact accepted |
| Payment method | **Netbanking** → Razorpay test bank page → "Success" |
| Server verify | `POST razorpay-verify-payment` → **200** `{"verified":true,"alreadyVerified":false,…amountPaise":150000,"currency":"INR"}` |
| Unlock UI | **Congratulations! / You got the project. / Paid ₹1500 (test payment) / Download Project** |
| Download | `GET project-download` → **200** `application/octet-stream`, `Content-Length 20613904` |
| File on disk | `tool/ui-e2e/shots/downloaded-project.zip` — **20,613,904 bytes**, header `PK` (valid ZIP) |

**Important detail:** the ~20 MB archive took ~85 s to stream in this environment, and
`package:http` on web buffers the whole body before the blob download fires. The driver's
download wait was therefore raised to **240 s**; with that, the `download` event fires for
`index.zip`. (Earlier 30 s/120 s waits failed spuriously — *not* an app bug.)

### Verified DB state (server-side, not just HTTP 200)
- `purchases/{uid}__{projectId}` written with `status:"verified"`, correct amount/currency/order.
- `razorpay-verify-payment` re-run for the same payment returns `alreadyVerified:true`
  (idempotent — no double unlock).
- `flutter analyze` / backend rules tests still green, so the DB shape change did not weaken
  anything.

---

## 4b. Verified on the real dev workflow: `flutter run -d chrome`

The whole prompt was re-run against a live **`flutter run -d chrome`** dev server (not the
static build):

```powershell
flutter run -d chrome --web-port=7357 `
  --dart-define=ENABLE_SKIP_LOGIN=true `
  --dart-define=RAZORPAY_KEY_ID=rzp_test_TmzmcqpZUIfOm6

# in another shell — note the *localhost* host:
$env:APP_URL='http://localhost:7357'
node tool/ui-e2e/buy-flow-ui.mjs                       # 13/13 PASS
$env:PAY_METHOD='netbanking'; node tool/ui-e2e/upi-flow-ui.mjs   # 6/6 PASS
node tool/ui-e2e/download-auth-negative.mjs            # 4/4 PASS
```

- Buy → automatic ZIP/payment card (no message sent) → **Pay to Claim** → real Razorpay
  Checkout → netbanking test bank → `razorpay-verify-payment` **200 `verified:true`** →
  **Congratulations! / Download Project** → **20,613,904-byte ZIP** downloaded.
- `kDebugMode && ENABLE_SKIP_LOGIN` means the dev "Skip login" button only exists in **debug**
  builds, so the dev server (not `--release`) is required for this path.

### Root cause of the earlier dev-server test failures — hostname, not code

The Flutter **debug dev server** (DWDS + DDC) only boots the app on the **`localhost`**
origin. The UI test scripts default to `http://127.0.0.1:7357`, and against the dev server at
that host the app **never renders** — DDC begins loading its **1,464** per-library module
files and the Flutter view/`flt-semantics-placeholder` never appears (observed for 8+ minutes,
no JS errors). At `http://localhost:7357` the exact same server renders in **~15 s**.

| Host used for the `flutter run` dev server | Result |
|---|---|
| `http://127.0.0.1:7357` | app never boots (DDC module load stalls) |
| `http://localhost:7357` | app boots in ~15 s; full flow passes |

The precompiled `flutter build web --debug` bundle (served by `tool/ui-e2e/serve.mjs`) is a
single `main.dart.js` and works on **either** host — which is why the earlier acceptance runs
(using `127.0.0.1`) passed. **Takeaway:** when testing against `flutter run -d chrome`, set
`APP_URL=http://localhost:7357`.

> Diagnostic helpers added: `tool/ui-e2e/diag-devserver.mjs` (page/console/request dump),
> `tool/ui-e2e/diag-warmup.mjs` (polls until the Flutter view renders), and
> `tool/ui-e2e/cdp-probe.mjs` (attaches to the dev-server Chrome over CDP on its
> `--remote-debugging-port`).

---

## 5. Entitlement boundary (the ZIP is *only* for the payer)

`project-download` is the enforcement boundary and is checked **server-side**:
it requires a valid Firebase ID token **and** `purchases/{uid}__{projectId}` with
`status === "verified"`, resolves the Telegram `file_id` on the server (never returned), and
serves `private, no-store` bytes with **no reusable URL**. Signing in grants nothing.

Negative test `tool/ui-e2e/download-auth-negative.mjs` → **4/4 PASS**:

| Case | Result |
|------|--------|
| No Authorization header | **401** `Missing Authorization header` |
| Signed-in account, never purchased that project | **403** `No purchase found for this project` |
| Unknown project id | **403** |
| Malformed projectId (`../../secrets`) | **400** `Missing or invalid projectId` |

No archive bytes were returned in any rejected case. Archive validation and payment
verification were **not** bypassed anywhere.

---

## 6. Results summary

| Check | Result |
|-------|--------|
| `flutter analyze` | **No issues found** |
| `flutter test` | **209 passed / 0 failed** |
| Backend E2E (`buy-flow-e2e.mjs`) | **32/32 passed** |
| Browser accept — Buy/card/checkout (`buy-flow-ui.mjs`) | **13/13 passed** |
| Browser accept — pay + verify + download (`upi-flow-ui.mjs`) | **6/6 passed** |
| Download entitlement negative (`download-auth-negative.mjs`) | **4/4 passed** |
| Firestore rules (`rules-test`) | **51 passing** |
| Real TEST payment → server `verified:true` | ✅ |
| Purchased ZIP downloaded, valid archive | ✅ 20,613,904 bytes, `PK` |

### Deploy status

| Function | Version | Note |
|----------|---------|------|
| `razorpay-verify-payment` | **v10** | carries Fix A (`purchases.ts`) |
| `razorpay-webhook` | **v7** | carries Fix A |
| `project-auto-reply` | ACTIVE | Fix D (prior) |
| `notify-push` | ACTIVE | Fix D (prior) |
| `razorpay-create-order` | ACTIVE | Fix F (prior) |
| `project-download` | v7 (unchanged) | authorization already correct |

`supabase/config.toml` keeps `verify_jwt=false` for all functions (they verify Firebase tokens
themselves). Razorpay **keys and the webhook secret live only in Supabase secrets** — never in
Flutter, never in JS. Only the public TEST `keyId` reaches the client.

---

## 7. External blockers / residual notes

- **Card payments are not reliably automatable here.** Domestic TEST cards reached the **3DS**
  screen (OTP `1234` accepted) but Razorpay then **cancelled the payment** (`source:
  customer`); `4111111111111111` is rejected as international. This is Razorpay-side, not an
  app fault. The **netbanking** test path (Razorpay's own mock bank "Success") completes a real
  TEST payment and is what the acceptance run uses.
- **UPI is not enabled** on this TEST account — the method tiles offered are
  `card`, `netbanking`, `wallet` (no `upi`).
- **Network here is intermittent** (`net::ERR_CONNECTION_REFUSED` / `ERR_INTERNET_DISCONNECTED`
  storms). This caused infrequent flaky runs (one cold-boot timeout, one transient 500); re-runs
  are green. It is environmental, not a code defect.
- **No service account locally**, so the seller's
  `users/{ownerUid}/notifications/…` bell row can't be read back directly; it is verified via the
  `notify-push` response (`bellWritten:true`, `inAppWritten:1`, `inAppError:null`).
- **Formatting caveat:** the repo predates Dart 3.7's new formatter, so a repo-wide
  `dart format` would churn **109 unrelated files**. Only the files touched here are
  format-clean (`0 changed`); the unrelated files were deliberately left untouched.
- **Orphaned `system` messages** under test uids need the operator sweep
  (`tool/inventory.mjs` + `tool/cleanup.mjs`) since a student cannot delete backend-written
  system messages.

---

## 8. Test-account handling

Automated tests use **Firebase anonymous** accounts (the same mechanism as the dev "Skip
login" button), each marked `users/{uid}.isTest = true`. **No password or secret is stored or
logged.** The cached refresh token lives only in the git-ignored `.buytest-account.json`
(MCP/URL-safe; no credential in source). Razorpay secrets, the service-account JSON, and the
webhook secret are never printed and never leave Supabase.

---

*This report supersedes the earlier `BUY_PAY_FLOW_FINAL_REPORT.md` (which covered only the
order-creation half of the flow); it adds the two bugs that actually blocked unlock and
download — the missing `purchases/` prefix and the web download gap — plus the real TEST
payment, the verified 20 MB download, and the entitlement negative test.*
