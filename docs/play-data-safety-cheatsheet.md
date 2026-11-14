# Play Console — Data safety answers (draft)

Derived from what the code actually does. **Review every line against the
current build before submitting** — if the app changes, this must change with it.

Project: `student-project-app-4827`
Package: `com.studentproject.myapp`

---

## Do you or your app collect or share any of the required user data types?

**YES.**

Rationale: Google Sign-In returns name/email/photo; the app stores a profile,
requests, chat messages and attachments; FCM registers a device token.

---

## Data collected / shared

| Data type | Collected | Shared | Purpose | Optional? | Ephemeral? |
|---|---|---|---|---|---|
| Name | Yes | Yes | App functionality, Account management | Required | No |
| Email address | Yes | Yes | App functionality, Account management | Required | No |
| Photos and pictures | Yes | Yes | App functionality | **Optional** | No |
| Voice or audio recordings | Yes | Yes | App functionality | **Optional** | No |
| Files and docs | Yes | Yes | App functionality | **Optional** | No |
| Other user-generated content | Yes | Yes | App functionality | Required | No |
| Device or other IDs | Yes | No | App functionality | Required | No |
| App interactions | Yes | No | App functionality | Required | No |
| Crash logs | **No** | No | — | — | — |
| Location | **No** | No | — | — | — |
| Financial info | **No** | No | — | — | — |
| Health / Fitness | **No** | No | — | — | — |
| Web browsing | **No** | No | — | — | — |

**App interactions:** only whether a request/message was written, used to deliver a
push notification. No analytics SDK is installed.

---

## Who is the data shared with?

Declare **Telegram** and **Supabase**.

Justification, which you can keep on file:

- **Telegram** receives chat attachments (photos, voice, video, documents) because
  that is the file store. Only a `file_id` is kept in Firestore.
- **Supabase** hosts the Edge Functions that proxy those files and the push
  notifications.

Firebase (Google) is the project's own infrastructure and is **not** a third
party here.

⚠️ **This is the one judgement call on the form.** If you declare Telegram as a
share, users see "shared with third parties" on the store listing, which is
accurate and defensible. Under-declaring is the thing that gets apps removed,
so declare it. It does not block review.

### Encrypted in transit?
**Yes.** All three run over HTTPS/TLS. Answer Yes for every row.

---

## Do you provide a way to request data deletion?

**YES.** Required, and it is implemented:

- In-app: `Profile → Delete account`
- Web: `https://student-project-app-4827.web.app/delete-account.html`

If you select **No**, Play shows a Data safety warning on the listing and may
require justification. Select Yes.

---

## Data deletion — the honest note

The app deletes profile, requests, chat, sent messages, saved projects,
notifications and device tokens immediately.

Two things survive briefly, and this is stated plainly in the privacy policy
and on the delete-account page rather than hidden:

1. **The operator's replies** in the chat — removed within 7 days by
   `tool/purge-orphan-chats.mjs`. Deliberate: a student must not be able to
   delete the operator's messages.
2. **Attachments already delivered to Telegram** — removable on request,
   normally within 7 days. Telegram's Bot API offers no delete-file call for
   this flow.

The in-app dialog states both before the user confirms.

---

## Other Play Console declarations

| Question | Answer | Why |
|---|---|---|
| Ads | No | No ad SDK. |
| Target audience | **18 and over** | College students/adults; a paid service; avoids the Children/Families requirements. |
| News app | No | |
| COVID-19 contact tracing | No | |
| Government apps | No | |
| Financial features | No | No in-app payments. |
| Health | No | |
| Data encryption in transit | Yes | |
| Account deletion request mechanism | Provided | See above. |
| Government/health/finance declarations | All No | |

---

## Content rating questionnaire — expected answers

Expect **Everyone / PEGI 3**.

| Question | Answer | Note |
|---|---|---|
| Violence | No | |
| Sexuality / nudity | No | |
| Language | **Possible: users can type anything** | Chat is free text. |
| Controlled substances | No | |
| Gambling | No | |
| User-generated content: chat, messaging, forums | **YES** | Answers the UGC branches of the form. |
| Sharing location with other users | No | No location permission. |
| Digital purchases | **No** | My Purchases is a "coming soon" placeholder with no payment code. |
| Advertising ID | No | |
| Unrestricted internet access | **No** | The app cannot browse; it talks to our own backend only. |
| User can upload content | **YES** | Attachments. |

⚠️ **User-generated content is the one to prepare for.** Answering Yes pulls in
Play's UGC obligations. Mitigations already in place or planned:

- The chat is 1:1 with the developer operator, not public — private messaging is
  a materially different risk profile from a public feed, and worth saying in
  the reviewer notes.
- Attachments are extension + MIME allow-listed server-side.
- The owner can delete any message for moderation (already in the Firestore
  rules and tested).
- **Still recommended before launch:** a `report` path in Settings → Help &
  Support that opens an email to
  `<your contact email>`. It is one tile and it is the cheapest way to satisfy
  "a means for users to report objectionable content".

---

## Reviewer "App access" instructions (paste this)

```
Student Project App — how to test

SIGN IN
  Tap "Continue with Google" and use ANY Google account. No password, no
  special access is required to reach every student-facing feature.

  Student-facing features available to any account:
    - Home: submit a project request (title, description, submission date)
    - Collection: browse published projects, open a project, save/unsave
    - Messages: chat with the developer, send photo / voice / video / file
    - Profile: edit your name, college and department; read the Notification
      Centre; open About, Help & Support, Privacy Policy, Terms and
      "Delete account"
    - Push notifications: enable from Profile after signing in

ADMINISTRATOR TOOLS ARE DEVELOPER-ONLY AND NOT PART OF THIS REVIEW
  The Requests inbox, the all-students Messages inbox, project upload, price
  quoting and status changes are restricted to the developer's own account by
  design and cannot be exercised by a reviewer. The student-facing flow above is
  the complete user experience.

ACCOUNT DELETION (required by Google Play)
  In-app: Profile -> Delete account. A separate public page is published at:
  https://student-project-app-4827.web.app/delete-account.html
```

---

## Pre-submission checks

- [ ] The privacy policy is LIVE at the URL entered in Play Console (the Data
      safety card is not shown to users until a privacy policy URL exists).
- [ ] `.../delete-account.html` is live and loads over HTTPS.
- [ ] Every answer above re-checked against the release build.
- [ ] Screenshot text matches the reworded copy (no "ready-made", no "School").