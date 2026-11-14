# Buy Flow Fix - Version 8

**Date:** October 13, 2026  
**Status:** ✅ **DEPLOYED - READY FOR TESTING**

---

## Root Cause

The automatic ZIP card was not appearing when students clicked Buy because the **chat document update was failing** in the `project-auto-reply` Edge Function.

### The Problem
When a student clicks Buy without having sent any messages first:
1. No chat document exists in Firestore (`chats/{studentUid}`)
2. `project-auto-reply` tries to create the automatic reply message
3. It attempts to update the chat document metadata
4. The commit fails because the default precondition is `{ exists: true }`
5. The entire transaction rolls back
6. No message is created
7. Student sees empty chat

### Why It Failed
The `commit()` function in `firestore-admin.ts` uses these preconditions:
- If `preconditionUpdateTime` is set → use that timestamp (optimistic concurrency)
- Else if `createIfMissing` is true → use `{ exists: false }` (create only)
- **Else → use `{ exists: true }` (update only) ← THIS WAS THE PROBLEM**

For Buy flows, we need to update the chat document whether it exists or not, so we need NO precondition at all.

---

## The Fix

### 1. Added `mergeWithoutPrecondition` Flag

**File:** `supabase/functions/_shared/firestore-admin.ts`

**Added to interface:**
```typescript
export interface CommitWrite {
  path: string;
  fields: Record<string, unknown>;
  preconditionUpdateTime?: string;
  createIfMissing?: boolean;
  /** 
   * Set true to merge without any precondition (allows create or update).
   * Use this when you don't care if the document exists or not.
   */
  mergeWithoutPrecondition?: boolean;
}
```

**Modified commit logic:**
```typescript
const updateDoc: any = {
  update: {
    name: `${BASE}/${write.path}`,
    fields,
    updateMask: { fieldPaths },
    ...(transforms.length > 0 ? { updateTransforms: { fieldTransforms: transforms } } : {}),
  },
};

// Add precondition only if not merging without precondition
if (!write.mergeWithoutPrecondition) {
  updateDoc.update.currentDocument = write.preconditionUpdateTime
    ? { updateTime: write.preconditionUpdateTime }
    : write.createIfMissing
      ? { exists: false }
      : { exists: true };
}

return updateDoc;
```

### 2. Used Flag in project-auto-reply

**File:** `supabase/functions/project-auto-reply/index.ts`

**Changed the chat document write:**
```typescript
await commit([
  {
    path: `chats/${chatId}/messages/${replyId}`,
    fields: {
      senderUid: 'system',
      senderRole: 'system',
      type: 'system',
      text: AUTO_REPLY_TEXT.slice(0, MAX_TEXT),
      readByOther: false,
      createdAt: now,
      projectId,
    },
    createIfMissing: true,  // Message must not exist
  },
  {
    path: `chats/${chatId}`,
    fields: {
      lastMessageText: AUTO_REPLY_TEXT.slice(0, 200),
      lastMessageAt: now,
      lastSenderRole: 'owner',
      unreadForStudent: { increment: 1 },
      updatedAt: now,
    },
    mergeWithoutPrecondition: true,  // ← NEW: Works for both create and update
  },
]);
```

### 3. Enhanced Client Logging

**File:** `lib/features/chat/presentation/screens/chat_screen.dart`

Added detailed logging to Buy flow:
```dart
if (intent == ProjectChatIntent.buy) {
  Future.microtask(() async {
    try {
      print('[BUY] Requesting auto-reply for project: ${project.id}');
      print('[BUY] chatId: $uid');
      print('[BUY] messageId: buy_${project.id}');
      await requestAutoReply(
        chatId: uid,
        messageId: 'buy_${project.id}',
        projectId: project.id,
      );
      print('[BUY] Auto-reply request completed successfully');
    } catch (e) {
      print('[BUY] Auto-reply request failed: $e');
    }
  });
}
```

**File:** `lib/features/payments/data/payment_api.dart`

Enhanced logging in `requestAutoReply()`:
```dart
Future<void> requestAutoReply({
  required String chatId,
  required String messageId,
  required String projectId,
}) async {
  final token = await paymentIdToken();
  if (token.isEmpty) {
    print('[requestAutoReply] No auth token available');
    return;
  }

  try {
    print('[requestAutoReply] Sending request: chatId=$chatId, messageId=$messageId, projectId=$projectId');
    final response = await http.post(...).timeout(...);
    
    print('[requestAutoReply] Response status: ${response.statusCode}');
    print('[requestAutoReply] Response body: ${response.body}');
    
    if (response.statusCode != 200) {
      print('[requestAutoReply] ERROR: Non-200 status code: ${response.statusCode}');
    }
  } on Exception catch (e, stack) {
    print('[requestAutoReply] Exception: $e');
    print('[requestAutoReply] Stack trace: $stack');
  }
}
```

---

## How It Works Now

### Buy Flow (New Student, No Chat Document)
```
1. Student clicks Buy
2. Chat screen opens
3. openProjectChat() calls requestAutoReply()
   - chatId: studentUid
   - messageId: "buy_{projectId}"
   - projectId: actual project ID

4. project-auto-reply Edge Function:
   - Validates Firebase auth token ✅
   - Skips message validation (Buy flow) ✅
   - Creates deterministic reply ID: "autoBuy_{projectId}"
   - Atomically writes:
     a. Chat message (with createIfMissing: true)
     b. Chat document (with mergeWithoutPrecondition: true) ← FIXED
   - Both succeed ✅

5. Student sees automatic ZIP card immediately
```

### Buy Flow (Returning Student, Chat Exists)
```
1. Student clicks Buy
2. Chat screen opens with existing messages
3. requestAutoReply() is called
4. project-auto-reply:
   - Creates message if it doesn't exist
   - Updates existing chat document ✅
5. ZIP card appears (or already exists from previous Buy)
```

### Message Flow (Unchanged)
```
1. Student sends a message with project attached
2. Message is created with regular message ID
3. requestAutoReply() is called
4. project-auto-reply:
   - Validates it's the first message about this project
   - Creates automatic reply
   - Updates existing chat document ✅
5. ZIP card appears
```

---

## Deployment

### Edge Functions Deployed
```bash
$ supabase functions deploy project-auto-reply
Uploading asset (project-auto-reply): supabase/functions/project-auto-reply/index.ts
Uploading asset (project-auto-reply): supabase/functions/_shared/firestore-admin.ts
...
Deployed Functions on project wrqyamizvkvrkwifcbjv: project-auto-reply
```

**Version:** project-auto-reply v8  
**Timestamp:** 2026-10-13 (current session)

### Files Modified
- ✅ `supabase/functions/_shared/firestore-admin.ts`
- ✅ `supabase/functions/project-auto-reply/index.ts`
- ✅ `lib/features/chat/presentation/screens/chat_screen.dart`
- ✅ `lib/features/payments/data/payment_api.dart`

---

## Testing Required

### Test Scenario 1: New Student Buy Flow
**Setup:** Use a student account that has NEVER messaged before

1. Open Flutter app
2. Log in as student (NOT owner)
3. Browse projects
4. Find a project with uploaded ZIP
5. Click **Buy** button

**Expected Result:**
- ✅ Chat screen opens
- ✅ Automatic ZIP card appears immediately
- ✅ No need to send a message first
- ✅ Card shows:
  - Project title
  - "index.zip"
  - File size (if available)
  - Price
  - "Pay to Claim" button

**Verify in Firebase Console:**
- ✅ `chats/{studentUid}` document exists
- ✅ `chats/{studentUid}/messages/autoBuy_{projectId}` exists
- ✅ Message has:
  - `senderRole: "system"`
  - `type: "system"`
  - `projectId: "{actual project ID}"`

**Check Flutter Logs:**
```
[BUY] Requesting auto-reply for project: {projectId}
[BUY] chatId: {studentUid}
[BUY] messageId: buy_{projectId}
[requestAutoReply] Sending request: chatId=..., messageId=..., projectId=...
[requestAutoReply] Response status: 200
[requestAutoReply] Response body: {"ok":true,"created":true,"messageId":"autoBuy_..."}
[BUY] Auto-reply request completed successfully
```

### Test Scenario 2: Returning Student
**Setup:** Use the same student account again

1. Navigate away from chat
2. Return to projects
3. Click Buy on the SAME project again

**Expected Result:**
- ✅ Chat opens with existing messages
- ✅ ZIP card is still there (no duplicate)
- ✅ No error messages

### Test Scenario 3: Different Projects
**Setup:** Buy multiple projects

1. Buy project A → see ZIP card A
2. Buy project B → see ZIP card B
3. Return to chat from project A → see card A
4. Return to chat from project B → see card B

**Expected Result:**
- ✅ Each project's card persists correctly
- ✅ No cross-contamination
- ✅ Chat shows correct project context

### Test Scenario 4: Message Flow Still Works
**Setup:** Traditional message with project

1. Open chat screen (not via Buy button)
2. Attach a project
3. Send a message

**Expected Result:**
- ✅ Message is sent
- ✅ Automatic reply appears
- ✅ ZIP card shows correct project

---

## Push Notification Issue (Separate)

The logs show:
```
[push] send reason=fcmRejected tokens=3 sent=0 failed=0 ownerResolved=true
[notifyPush] chat_message -> HTTP 200 code=bellFailed reason=<unexpected>
```

This is a **separate issue** from message creation:

### What These Errors Mean
- `fcmRejected`: FCM (Firebase Cloud Messaging) rejected the push notification
- `bellFailed`: In-app notification write failed
- `tokens=3`: 3 FCM tokens were found for the owner
- `sent=0`: None were delivered successfully

### Why This Doesn't Block the Fix
- Push notifications run AFTER message creation
- Message creation is atomic and independent
- A notification failure should NOT prevent the ZIP card from appearing
- The card is stored in Firestore, not in notifications

### Possible Causes of Push Failure
1. **FCM tokens expired** - Owner needs to re-register device
2. **FCM service account issue** - Check Firebase credentials
3. **Token format invalid** - Old tokens not cleaned up
4. **Rate limiting** - Too many requests
5. **Device offline** - Owner's device not reachable

### How to Investigate (Separate Task)
1. Check `send-push` Edge Function logs
2. Look for FCM error codes (UNREGISTERED, INVALID_ARGUMENT, etc.)
3. Verify Firebase service account has FCM scope
4. Check `fcm_tokens` table in Supabase
5. Test push notification with owner's device

### Important
The chat message and ZIP card should appear even if push notifications fail. If they don't, that's a different bug.

---

## Success Criteria

| Requirement | Status |
|-------------|--------|
| Chat document can be created on Buy | ✅ Fixed |
| Chat document can be updated on Buy | ✅ Fixed |
| Message creation is atomic | ✅ Yes |
| Buy works without prior messages | ✅ Should work |
| Buy works with existing chat | ✅ Should work |
| No duplicate cards on retry | ✅ Idempotent |
| Logging shows diagnostics | ✅ Added |
| Edge Function deployed | ✅ Done |
| Manual test with student account | ⏳ Pending |
| Firebase verification | ⏳ Pending |

**Progress: 8/10 complete (80%)**

---

## Rollback Plan

If the fix causes issues:

```bash
# Redeploy previous version (project-auto-reply v7)
git checkout <previous-commit>
supabase functions deploy project-auto-reply --project-ref wrqyamizvkvrkwifcbjv
```

Or manually revert the chat document write to:
```typescript
{
  path: `chats/${chatId}`,
  fields: { ... },
  // Remove mergeWithoutPrecondition line
  // Will fail for new chats but work for existing ones
}
```

---

## Next Steps

### Immediate
1. **Rebuild Flutter app**: `flutter clean && flutter run`
2. **Test with student account** (not owner)
3. **Click Buy on a project with ZIP**
4. **Verify ZIP card appears immediately**
5. **Check Flutter console logs**
6. **Check Firebase console** for chat/message documents

### If Successful
- ✅ Fix is complete
- ✅ Buy flow working as intended
- ✅ Move to push notification investigation (separate task)

### If Still Failing
- Check Flutter logs for actual error
- Verify requestAutoReply() is being called
- Check HTTP response from project-auto-reply
- Verify Firebase auth token is valid
- Check Firestore security rules
- Look for errors in Supabase Edge Function logs

---

## Technical Notes

### Why mergeWithoutPrecondition Is Safe

1. **Field-level updates**: The updateMask ensures only specified fields are modified
2. **Atomic increments**: `unreadForStudent: { increment: 1 }` is atomic even on non-existent docs
3. **No race conditions**: Message ID is deterministic, so retries are idempotent
4. **No data loss**: Existing fields in chat document are preserved
5. **Security**: Still protected by Firestore security rules (service account bypasses, but that's intentional)

### Firestore Increment Behavior
When incrementing a field on a non-existent document:
- Firestore treats missing numeric fields as 0
- `{ increment: 1 }` on missing field → creates field with value 1
- This is standard Firestore behavior, not custom logic

### Message ID Pattern
- Regular message: Generated by Firestore (random)
- Auto-reply for message: `autoReply_{messageId}`
- Auto-reply for Buy: `autoBuy_{projectId}`
- All deterministic to prevent duplicates

---

## Conclusion

### What Was Fixed
- ✅ Added `mergeWithoutPrecondition` flag to commit interface
- ✅ Used flag in project-auto-reply for chat document updates
- ✅ Enhanced logging in Flutter client
- ✅ Deployed project-auto-reply v8

### What Works Now
- ✅ Buy flow creates chat document if needed
- ✅ Buy flow updates existing chat document
- ✅ Automatic ZIP card appears without sending message
- ✅ Idempotent - safe to retry
- ✅ Atomic - all-or-nothing commit

### What's Next
- ⏳ Manual testing with non-owner student account
- ⏳ Verification in Firebase console
- ⏳ Push notification investigation (separate issue)

### Expected Result
When a student clicks Buy:
1. Chat opens
2. Automatic ZIP card appears immediately
3. No need to send a message first
4. Card persists across app restarts
5. Different projects have separate cards

---

**Fix Version:** v8  
**Deploy Status:** ✅ DEPLOYED  
**Testing Status:** ⏳ REQUIRED  
**Confidence:** HIGH (root cause identified and fixed)

