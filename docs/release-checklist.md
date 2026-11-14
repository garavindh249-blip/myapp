# Release checklist — Google Play (Android)

Everything here is a **[YOU]** command: run it in your own PowerShell terminal.
Passwords and tokens are never typed into a command line, printed, or stored in
this repository.

Order matters. Do not skip ahead — each section depends on the previous one.

---

## 0. Prerequisites

- [ ] Play developer account created and **identity verified** (one-time $25).
      This is the long pole — start it first, it can take days.
- [ ] Flutter 3.41.7, JDK 17, Android SDK 36 all working (`flutter doctor`).
- [ ] `flutter analyze` clean and `flutter test` green.

---

## 1. Keystore + signing (DO FIRST, BACK UP IMMEDIATELY)

### 1.1 Create the upload keystore

`keytool` asks for passwords interactively. **Type them; never pass them as
arguments.**

```powershell
# [YOU] — run from the project root
keytool -genkeypair -v `
  -keystore android\app\upload-keystore.jks `
  -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Choose a password you can store in a password manager. There is no recovery.

### 1.2 Create `android/key.properties`

```powershell
# [YOU]
@"
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=upload
storeFile=upload-keystore.jks
"@ | Set-Content -LiteralPath android\key.properties -NoNewline
```

`storeFile` is relative to `android/app/`. The file is git-ignored.

> **Never commit `android/key.properties` or `*.jks`.** Check before every
> commit: `git status` must not list either.

### 1.3 Back up in TWO places

- [ ] Copy `android\app\upload-keystore.jks` to an **encrypted** cloud drive
      (or password-manager file attachment).
- [ ] Copy it to an **offline** USB / external disk.
- [ ] Store the two passwords in a password manager.

**Losing the upload key means you can never update this app on Play.** Keep the
passwords somewhere you will find them in 2 years.

### 1.4 Confirm the key is ignored

```powershell
# [YOU] — expect no output
git check-ignore -v android\key.properties android\app\upload-keystore.jks
```

---

## 2. Register the upload key fingerprints in Firebase

### 2.1 Read the SHA-1 and SHA-256 of the upload key

```powershell
# [YOU] — asks for the keystore password. Copy BOTH fingerprints below.
keytool -list -v -keystore android\app\upload-keystore.jks -alias upload
```

In the output find:

- `SHA1:`   → e.g. `AA:BB:...:FF`
- `SHA256:` → e.g. `AA:BB:...:FF` (one segment longer)

Neither is a secret.

### 2.2 Find the Firebase app id

```powershell
# [YOU]
firebase apps:list --project student-project-app-4827
```

Note the `Android app ID` for `com.studentproject.myapp` — the long
`1:...:android:...` string. It is already in `firebase.json` if you need it.

### 2.3 Add both fingerprints

```powershell
# [YOU] — substitute your own values
firebase apps:android:sha:create <APP_ID> <YOUR_UPLOAD_SHA1>  --project student-project-app-4827
firebase apps:android:sha:create <APP_ID> <YOUR_UPLOAD_SHA256> --project student-project-app-4827
```

Equivalent to adding them in the console under
**Project settings → Your apps → the Android app → Add fingerprint**.

Then download the refreshed `android/app/google-services.json` from
**Project settings → Your apps → google-services.json** and overwrite the local
one (the API key inside is public by design; it is not a secret).

### 2.4 ⚠️ THE PLAY APP SIGNING SHA-1 — do NOT skip this

Play Console mints a **second, different** key called the *app-signing key*.

- Your **upload** key proves an upload is really yours.
- The **app-signing** key is what actually signs the app users install.

Google sign-in in the store build fails unless the **app-signing** SHA-1 is also
registered in Firebase. Your sideloaded APK works fine without it, so this
only shows up after upload.

```powershell
# After your FIRST upload:
# Play Console -> Test and release -> Setup -> App signing
#   -> App integrity -> App signing key certificate
#   -> "SHA-1 certificate fingerprint"  -> copy it

# [YOU]
firebase apps:android:sha:create <APP_ID> <PLAY_APP_SIGNING_SHA1> --project student-project-app-4827
```

Then download `google-services.json` **again**, rebuild, and re-test.

### 2.5 Restrict the API keys (Google Cloud Console — manual)

The API keys in `firebase_options.dart` / `google-services.json` are **public by
design**. What matters is that they are *restricted*:

1. [Cloud console](https://console.cloud.google.com/apis/credentials) →
   **APIs & Services → Credentials**
2. For each **API key** used by the Android app:
   - **Application restrictions → Android apps**
   - Package `com.studentproject.myapp`
   - Add fingerprints: **upload SHA-1**, **upload SHA-256**, and
     **Play app-signing SHA-1**
3. **API restrictions** → restrict to only what the app uses:
   Identity Toolkit, Cloud Firestore, Firebase Cloud Messaging,
   Firebase Installations, Instance ID.
4. Never restrict by IP — mobile networks roam.

---

## 3. Clean the test data (before disabling Anonymous)

Anonymous sign-in must keep working until this is finished, because the Skip
login code is already gone and any surviving anonymous account will be locked
out permanently once the provider is disabled.

### 3.1 Credentials

```powershell
# [YOU] — Option A (no key file). Best if you have gcloud:
gcloud auth application-default login

# [YOU] — Option B: use a key file you already have, in YOUR session only.
# Never copy it into the project folder.
$env:GOOGLE_APPLICATION_CREDENTIALS = "C:\secure\YOUR-KEY.json"
```

```powershell
# [YOU]
npm i -D firebase-admin
```

### 3.2 Read-only inventory

```powershell
# [YOU] — changes nothing
node tool\inventory.mjs
```

Reports: test users (`isTest`, no email, incomplete profile), their requests,
chats, message counts, device tokens and notifications, plus any projects that
look like test content. **Read the list before going further.**

### 3.3 Approve, then clean

Create `approved-uids.txt` in the project root, one uid per line (`#` comments
allowed):

```powershell
# [YOU] — edit this file after reading the inventory
notepad approved-uids.txt
```

```powershell
# [YOU] — DRY RUN first, prints the plan, deletes nothing
node tool\cleanup.mjs --file approved-uids.txt

# [YOU] — only when the plan above is correct
node tool\cleanup.mjs --file approved-uids.txt --yes
```

### 3.4 Sweep the orphaned owner replies

```powershell
# [YOU] — dry run
node tool\purge-orphan-chats.mjs

# [YOU] — delete
node tool\purge-orphan-chats.mjs --yes
```

### 3.5 Disable Anonymous sign-in — LAST, after the cleanup

Firebase console → **Authentication → Sign-in method → Anonymous → Disable**.

After this, any account still signed in anonymously is permanently locked out
and cannot ever sign in again. Confirm no test account is left.

⚠️ Also delete any **remaining test users in the Authentication console** —
`cleanup.mjs` removes Firestore data, not Auth accounts.

---

## 4. Telegram bot token rotation

> **Same bot, `/revoke`.** Do NOT create a second bot: Telegram `file_id`s are
> bot-specific, so a new bot would break **every existing project image and chat
> attachment**. `/revoke` keeps the bot identity and its file references valid.
>
> Timing: `/revoke` invalidates the old token **immediately**, so expect a
> window of roughly 1–2 minutes where uploads and downloads fail while you set
> the new secret. Do this when you are not actively using the app.

```powershell
# [YOU] 1. Telegram -> BotFather -> /revoke -> copy the NEW token.
#        The old token stops working the moment you confirm.

# [YOU] 2. Read it without it ever appearing on screen or in PowerShell history.
$secure = Read-Host 'New TELEGRAM_BOT_TOKEN' -AsSecureString
$bstr   = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
$plain  = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

# [YOU] 3. Write it to a temp file and push it through the CLI, so the value
#        never appears in argv or in PSReadLine history.
$tmp = Join-Path $env:TEMP ("spa-secrets-" + [guid]::NewGuid() + ".env")
Set-Content -LiteralPath $tmp -Value "TELEGRAM_BOT_TOKEN=$plain" -NoNewline
supabase secrets set --project-ref wrqyamizvkvrkwifcbjv --env-file $tmp
Remove-Item -LiteralPath $tmp -Force

# [YOU] 4. Scrub the variable, then list NAMES and timestamps only.
Remove-Variable plain, secure -ErrorAction SilentlyContinue
supabase secrets list --project-ref wrqyamizvkvrkwifcbjv
```

No function redeploy is needed — secrets are read at runtime.

⚠️ **Do not delete** `TELEGRAM_CHANNEL_ID`, `OWNER_EMAILS` or
`FIREBASE_SERVICE_ACCOUNT_JSON`. Production functions depend on all three.

### Verification — uploads AND downloads (both directions use the token)

1. [YOU] As the **owner**, upload a project image → it appears in Collection
   (grid thumbnail **and** the detail page: two downloads).
2. [YOU] As a **student**, send a photo in chat → visible to both of you.
3. [YOU] As the **student**, open that photo, then a voice note, then a `.pdf`.
4. [YOU] Submit a project request → the **owner receives the push**. This also
   proves `FIREBASE_SERVICE_ACCOUNT_JSON` is still good.

### Rotating the Firebase service-account key later

1. GCP console → **IAM & Admin → Service Accounts → your key → Add key → JSON**
2. Set it with the same `Read-Host -AsSecureString` pattern as above
   (`FIREBASE_SERVICE_ACCOUNT_JSON`).
3. Run verification step 4 above.
4. **Then** delete the old key in the console.

Delete only **your local copy** of the JSON. Never delete the secret itself.

---

## 5. Build the release

```powershell
# [YOU]
flutter clean
flutter pub get
flutter analyze                       # must be clean
flutter test                          # must pass

flutter build appbundle --release     # build\app\outputs\bundle\release\app-release.aab
flutter build apk     --release       # build\app\outputs\flutter-apk\app-release.apk
```

**Uninstall the debug build first** — a different signing key produces
`INSTALL_FAILED_UPDATE_INCOMPATIBLE`.

```powershell
# [YOU] with USB debugging, or copy the APK to the phone and tap it
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

### Release-build test checklist

Use a **throwaway Google account** for the deletion tests.

| # | Test | Expected |
|---|---|---|
| 1 | Fresh install, sign in with Google | Lands on profile setup |
| 2 | Complete profile | Home appears |
| 3 | Collection loads | Images render (exercises `telegram-file`) |
| 4 | Open a project | Detail page, images, features |
| 5 | Save / unsave | Heart toggles, persists |
| 6 | Submit a project request | Success screen; owner gets a push |
| 7 | Open chat, send text | Appears on both sides |
| 8 | Send a **photo** | Renders; opens full-screen |
| 9 | **Record and send a voice note** | Mic permission asked; plays back |
| 10 | Send a **file** (`.pdf`) | Downloads and opens |
| 11 | Send a video | Plays |
| 12 | Notifications ON | Permission asked; a test push arrives |
| 13 | Background the app, get a push | Notification shade shows the **white cap icon**, tap opens the right chat |
| 14 | About page | Privacy / Terms / Delete links open in the browser |
| 15 | **Delete account** (throwaway account) | See the block below |
| 16 | Sign in again with the same account | **Impossible** — account is gone |
| 17 | Owner account → Delete account | Explains it is the developer account; deletes nothing |
| 18 | Launcher icon | Indigo adaptive icon; themed icon on Android 13+ |
| 19 | Cold start | Indigo splash, no white flash |

#### #15 in detail — account deletion

1. Profile → **Delete account**.
2. The dialog lists exactly what is removed and what is kept.
3. Tick the checkbox → **Delete my account** → confirm dialog.
4. Google re-auth appears → choose the account → **Allow**.
5. The result screen lists each step and its count.
6. Sign in again → must fail / offer a brand-new account.
7. `node tool\purge-orphan-chats.mjs` (dry run) should then list that uid.

---

## 6. Play Console, in order

1. **Create app** — name, default language English, category **Education**,
   free.
2. **App content**
   - Privacy policy URL: `https://student-project-app-4827.web.app/privacy.html`
   - **Data safety** — use `docs/play-data-safety-cheatsheet.md`
   - **Content rating** — same document
   - **Target audience: 18+**
   - **App access** — reviewer instructions in the same document
3. **Store listing** — copy in `docs/play-listing-copy.md`, plus a 512×512 icon,
   a 1024×500 feature graphic and ≥2 screenshots from the release build.
4. **Internal testing → Create release → upload the `.aab` → release notes →
   Save → Send test.**
   Install from the Play test link on a second device and re-run the checklist
   above. **This is the gate — do not go to Production until it passes.**
5. After the first upload: register the **Play app-signing SHA-1** (§2.4),
   refresh `google-services.json`, rebuild, re-test Google sign-in.
6. **Production → Create release → rollout.**

---

## 7. Pre-launch checklist

- [ ] Release AAB signed with the upload key (not debug)
- [ ] Keystore backed up in 2 places; passwords in a password manager
- [ ] Upload **and** app-signing SHA-1 both registered in Firebase
- [ ] Target API 36 confirmed in the AAB
- [ ] No "Skip login", no test strings, no `debugPrint` in release logs
- [ ] `flutter analyze` clean, `flutter test` green
- [ ] Account deletion verified on a throwaway Google account
- [ ] Privacy policy + delete-account page live over HTTPS
- [ ] Data safety submitted
- [ ] 512×512 icon, feature graphic, ≥2 screenshots uploaded
- [ ] `allowBackup=false`; no app data in backups
- [ ] Notification icon is a white silhouette, not the launcher square
- [ ] Telegram token rotated; uploads and downloads re-verified
- [ ] Test data deleted; Anonymous provider disabled
- [ ] No `.jks` / `key.properties` anywhere in git

---

## Before the Play Store release — REMOVE THE DIAGNOSTICS SCREEN

> ⚠️ **REQUIRED BEFORE UPLOAD.**

`Profile → Notification status` (route `/notification-status`) is a **testing
aid**. It is visible to EVERY signed-in user, including students.

Remove or hide it before the Play Store release:

- **Hide it** — in `lib/features/profile/profile_tab.dart`, delete the
  `ProfileTile` with `title: 'Notification status'`, and delete the
  `GoRoute(path: '/notification-status')` in
  `lib/features/core/router/app_router.dart`.
- **Then** delete `lib/features/notifications/presentation/screens/notification_status_screen.dart`.

Why it must go: a shipped diagnostics screen tells a Google Play reviewer the
app is unfinished, it exposes internal server reasons to anyone who looks, and
the two buttons let any user call `send-push` on demand.

Leaving it in does NOT break the app — push still works without it. The
`debugPrint` lines it mirrors are safe to keep (they carry only a reason and
counts, never a token, uid or message), though you can remove those too.

---

## After v1 — deliberately NOT done now

Agreed and recorded so they are not lost. None of these block v1.

| # | Item | Why later |
|---|---|---|
| 8 | `fileId` is effectively a bearer capability token. `telegram-file` lets any signed-in user fetch any `fileId`, and omitting `chatId` skips the chat check. | `file_id`s are ~64 unguessable chars so it is not enumerable, but one leak (a screenshot, a shared log) exposes that attachment. Fix: derive the expected chat from the Firestore doc server-side, and namespace project vs chat file ids. |
| 9 | Error text leaks upstream Telegram messages verbatim from `telegram-upload` / `telegram-file`. | Wrap both with the same `safeReason` filter `notify-push` already uses. |
| 10 | No throttle on request creation. After Anonymous is off, a free Google account still allows unlimited writes against the free-tier Firestore budget. | Firestore rules cannot count; needs an Edge Function gate. |
| 11 | One service-account key with datastore + identitytoolkit + messaging rights. | Split into three keys so one leak is not three capabilities. |
| 12 | `Send test notification` was made owner-only, but the `notify-push` `test` type is still callable by any signed-in user. | Harmless (self-target only, 5/hour) but it costs free-tier invocations. Gate the endpoint. |
| 13 | No App Check. Deliberately off for v1. | Play Integrity is free on Spark but quota-limited and false-positives on de-Googled ROMs and emulators, locking out real users. It also does not gate Supabase natively — the token must be verified inside each function. Not worth the support load before launch. |
| 14 | Rate limits are per-isolate (already documented in `notify-push` and `telegram-upload`). | Bypassable by spreading across instances; making it exact needs shared state the free plan has no equivalent for. Accepted. |
| 15 | VAPID key in `device_token_repository.dart`. | **Public by design — no action.** Listed only so nobody "fixes" it later. |
| 16 | Dependency freshness. | Run `flutter pub outdated` and review. |
| 17 | A "Report a problem" tile in Help & Support. | Cheap, and the easiest way to satisfy Play's UGC reporting expectation. |
| 18 | Dart `--obfuscate --split-debug-info`. | Optional hardening; a common source of "works in debug, dies in release". Try on a branch with full testing. |

---

## Post-release

- [ ] After each release: bump `version: X.Y.Z+N` in `pubspec.yaml` — the
      `+N` (versionCode) **must** increase or Play rejects the upload.
- [ ] `firebase deploy --only firestore:rules --project student-project-app-4827`
      after any rules change.
- [ ] Keep the keystore safe for the life of the app.