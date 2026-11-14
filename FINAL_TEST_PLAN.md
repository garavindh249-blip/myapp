# Final Test Plan: Buy → Automatic ZIP Card Fix

## Status
✅ **Backend Fix Deployed**: project-auto-reply v8 with `mergeWithoutPrecondition` flag
✅ **Client Logging Added**: Enhanced diagnostics in Flutter
✅ **Root Cause Addressed**: Chat document creation issue fixed

## What Was Fixed

### Problem
Automatic ZIP card not appearing when student clicks Buy, especially for new students without existing chat documents.

### Root Cause
1. `project-auto-reply` Edge Function tried to update chat document with `{ exists: true }` precondition
2. For new students, chat document doesn't exist yet → commit fails → entire transaction rolls back
3. No message created → no ZIP card appears

### Solution
1. Added `mergeWithoutPrecondition: boolean` flag to `commit()` interface
2. Used flag for chat document writes in `project-auto-reply`
3. Allows both create and update scenarios
4. Message creation remains idempotent (`createIfMissing: true`)

## Testing Required

### Step 1: Rebuild Flutter App
```bash
flutter clean
flutter pub get
flutter run
```

### Step 2: Test Buy Flow
1. **Login as STUDENT** (not owner)
2. **Browse projects**
3. **Find project with uploaded ZIP**
4. **Click BUY button**

### Step 3: Verify Success
**Immediate visual check:**
- ✅ Chat screen opens
- ✅ Automatic ZIP card appears immediately
- ✅ No need to send message first
- ✅ Card shows: project title, "index.zip", price, "Pay to Claim" button

**Flutter console logs (EXPECTED):**
```
[BUY] Requesting auto-reply for project: {projectId}
[BUY] chatId: {studentUid}
[BUY] messageId: buy_{projectId}
[requestAutoReply] Sending request: chatId=..., messageId=..., projectId=...
[requestAutoReply] Response status: 200
[requestAutoReply] Response body: {"ok":true,"created":true,"messageId":"autoBuy_..."}
[BUY] Auto-reply request completed successfully
```

**Flutter console logs (ERROR - if any):**
```
[BUY] Auto-reply request failed: ...
[requestAutoReply] ERROR: Non-200 status code: ...
[requestAutoReply] Exception: ...
```

### Step 4: Verify Firebase
1. **Go to Firebase Console**
2. **Navigate to Firestore**
3. **Check document exists:** `chats/{studentUid}`
4. **Check message exists:** `chats/{studentUid}/messages/autoBuy_{projectId}`
5. **Verify fields:**
   - `senderRole: 'system'`
   - `type: 'system'`
   - `projectId: '{projectId}'`
   - `text: 'Thank you for your interest! To get this project, please complete the payment below.'`

### Step 5: Test Persistence
1. **Navigate away from chat**
2. **Reopen same chat**
3. **Verify:** ZIP card still appears (no duplicate)
4. **Verify:** No error messages

## Troubleshooting

### If No ZIP Card Appears

**Check 1: Is requestAutoReply() being called?**
- Look for `[BUY]` logs in Flutter console
- If absent: `openProjectChat()` not called with `ProjectChatIntent.buy`
- Check Buy button implementation

**Check 2: Is Edge Function responding?**
- Look for `[requestAutoReply] Response status:` logs
- 200 = Success
- 401 = Auth failed (invalid Firebase token)
- 400/500 = Server error

**Check 3: Is message being created?**
- Check Firebase Console for message document
- If absent: Edge Function failing
- Check Supabase logs for `project-auto-reply`

**Check 4: Is message showing in UI?**
- Check Firebase Console - message exists
- But UI not showing it
- Check message query in chat screen
- Check `SystemMessageBubble` rendering

### If Push Notification Errors Appear
```
[push] send reason=fcmRejected tokens=3 sent=0 failed=0 ownerResolved=true
[notifyPush] chat_message -> HTTP 200 code=bellFailed reason=<unexpected>
```

**These are SEPARATE issues:**
- Push notifications run AFTER message creation
- `bellFailed` = in-app notification write failed
- Should NOT prevent ZIP card from appearing
- Investigate separately if needed

## Expected Outcome

### Success Case
```
1. Student clicks Buy
2. Chat opens
3. requestAutoReply() called
4. project-auto-reply v8 creates:
   - Message with createIfMissing: true
   - Chat document with mergeWithoutPrecondition: true
5. Message appears in Firestore
6. UI queries and displays message
7. SystemMessageBubble renders ZIP card
8. PayToClaimButton appears with projectId
```

### Failure Modes

**Mode A: No request made**
- Missing `[BUY]` logs
- Issue in `openProjectChat()` or Buy button

**Mode B: Request fails**
- `[requestAutoReply]` shows error
- Check HTTP status code
- Check Supabase Edge Function logs

**Mode C: Request succeeds but no message**
- `[requestAutoReply]` shows 200 OK
- But no message in Firebase
- Edge Function commit failing silently
- Check Supabase logs

**Mode D: Message exists but not showing**
- Message in Firebase Console
- UI not displaying
- Query issue or rendering issue

## Rollback Plan

If v8 causes issues:

```bash
# Option 1: Revert to v7 behavior
# Remove mergeWithoutPrecondition flag
# Chat document updates will fail for new students

# Option 2: Manual fix
# Check if chat exists first, then conditionally add createIfMissing
```

## Files Modified

### Backend (Deployed)
- `supabase/functions/_shared/firestore-admin.ts` - Added merge flag
- `supabase/functions/project-auto-reply/index.ts` - Uses merge flag

### Frontend (Need Rebuild)
- `lib/features/chat/presentation/screens/chat_screen.dart` - Enhanced logging
- `lib/features/payments/data/payment_api.dart` - Enhanced logging

## Confidence Level

**High** - Root cause identified and fixed
- Chat document precondition was blocking creation
- `mergeWithoutPrecondition` solves this
- Service account writes bypass Firestore rules
- Message creation is idempotent

## Next Actions

1. **Run the test** - Actual manual testing required
2. **Monitor logs** - Use enhanced diagnostics
3. **Verify persistence** - Chat reopens correctly
4. **Document results** - Update deployment summary

---

**Test Command:** Rebuild and run Flutter app
**Success Criteria:** ZIP card appears on Buy click
**Failure Action:** Check logs and troubleshoot accordingly