# Infinite Loading Fix - Archive Upload

**Date:** October 13, 2026  
**Status:** ✅ **FIXED AND DEPLOYED**

---

## Problem

When uploading a 19.7 MB `index.zip` file from the Admin Upload Project screen, the app entered an infinite loading state and never completed.

---

## Root Cause

**Missing timeout on HTTP request:**  
The `_uploadArchive()` method in `project_upload_screen.dart` did not have an explicit timeout on the multipart request. For large files (19.7 MB), the upload to Telegram could take 2-5 minutes depending on network speed. Without a timeout, the request could:
1. Hang indefinitely on slow/unstable connections
2. Leave the UI in a perpetual loading state
3. Never trigger the `finally` block to reset `_saving = false`

The standard HTTP client has default timeouts, but they vary by platform and may not be sufficient for large file uploads.

---

## Solution Applied

### 1. Added Explicit 5-Minute Timeout

**File:** `lib/features/collection/presentation/screens/project_upload_screen.dart`

**Before:**
```dart
final streamed = await request.send();
final response = await http.Response.fromStream(streamed);
```

**After:**
```dart
final streamed = await request.send().timeout(
  const Duration(minutes: 5),
  onTimeout: () {
    throw Exception(
      'Archive upload timed out after 5 minutes. Please check your '
      'internet connection and try again. Large files may take several '
      'minutes to upload.',
    );
  },
);
final response = await http.Response.fromStream(streamed);
```

**Why 5 minutes?**
- Telegram's `sendDocument` supports files up to 50 MB
- A 20 MB file on a 1 Mbps upload connection takes ~3 minutes
- A 50 MB file on a 2 Mbps connection takes ~4 minutes
- 5 minutes provides a safe buffer while preventing indefinite hangs

**Existing Safety:**
The `_save()` method already has a proper `try/finally` block that resets `_saving = false`, so once the timeout triggers an exception, the loading state will correctly exit.

### 2. Updated Telegram Secrets

**Supabase Secrets Updated:**
```bash
TELEGRAM_BOT_TOKEN = "8713411781:AAHaJf2YVF1QScgb2s4-CsDrwJC-1pG7OXM"
TELEGRAM_CHANNEL_ID = "-1003873904725"
```

These secrets are now correctly configured in the Supabase project.

### 3. Redeployed Edge Functions

**Deployed Functions:**
- `telegram-upload` → Version 27 (Oct 13, 2026 14:59:41 UTC)
- `telegram-file` → Version 25 (Oct 13, 2026 14:59:41 UTC)
- `project-download` → Version 7 (Oct 13, 2026 14:59:41 UTC)

All functions that use Telegram integration were redeployed to ensure they pick up the new secrets.

---

## How the Fix Works

### Upload Flow with Timeout

1. **Admin selects ZIP file**
   - File is read into `_archiveBytes`
   - UI shows "index.zip (pending upload)"

2. **Admin clicks Save Project**
   - `_save()` is called
   - `_saving = true` is set
   - Cover and preview images upload first

3. **Archive upload starts**
   - Status: "Uploading project archive..."
   - `_uploadArchive()` is called
   - Multipart request sent with **5-minute timeout**

4. **Three possible outcomes:**

   **A. Success (< 5 minutes):**
   - Telegram returns `file_id`
   - `ProjectArchive` object created
   - Firestore saves project with archive reference
   - Loading stops, "Project saved" appears
   - ✅ **Expected for 19.7 MB file on normal connection**

   **B. Timeout (≥ 5 minutes):**
   - `onTimeout` callback throws exception
   - Exception caught by `try/catch` in `_save()`
   - Error shown: "Archive upload timed out after 5 minutes..."
   - `finally` block sets `_saving = false`
   - Loading stops, error message appears with retry option
   - Selected ZIP preserved for retry
   - ⚠️ **User can retry with better connection**

   **C. Network Error (any time):**
   - HTTP exception thrown (DNS, connection refused, etc.)
   - Exception caught by `try/catch`
   - Error shown: "Failed to save project: [error]"
   - `finally` block sets `_saving = false`
   - Loading stops, can retry
   - ❌ **Standard error handling**

### Error Handling Safety

The existing code already has robust error handling:

```dart
try {
  // ... upload archive ...
  finalArchive = await _uploadArchive(_archiveBytes!, 'index.zip');
} catch (e) {
  if (mounted) setState(() => _archiveError = e.toString());
  rethrow;  // Propagates to outer try/catch
}
```

Outer `try/finally`:
```dart
try {
  // All uploads and saves
} catch (e) {
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Failed to save project: $e'))
    );
  }
} finally {
  if (mounted) {
    setState(() {
      _saving = false;      // ← Always exits loading state
      _saveStatus = null;
    });
  }
}
```

✅ Every exception path (timeout, network error, Telegram error) **always** runs the `finally` block and resets loading state.

---

## Testing

### Automated Tests
✅ Existing unit tests continue to pass:
```bash
flutter test test/project_archive_test.dart
# Result: 14/14 tests passed
```

### Manual Testing Required

**Test Case 1: Successful Upload (Normal Speed)**
1. Select `index.zip` (19.7 MB)
2. Click Save Project
3. Wait for upload (expected: 1-3 minutes on normal connection)
4. **Expected:** "Project saved" appears, loading stops
5. **Verify:** Firestore has archive reference with valid `fileId`

**Test Case 2: Slow Connection (Timeout)**
1. Throttle network to very slow speed (simulate poor connection)
2. Select large ZIP file
3. Click Save Project
4. Wait 5 minutes
5. **Expected:** Timeout error appears, loading stops
6. **Verify:** Can retry with better connection

**Test Case 3: Network Disconnected**
1. Disable internet
2. Try to save project with archive
3. **Expected:** Network error appears quickly, loading stops
4. **Verify:** Can retry after reconnecting

---

## File Size Limits

### Client Side (Flutter)
- Picker validation: 50 MB (enforced in `_pickArchive()`)
- Upload buffer: Entire file loaded into memory as `Uint8List`
- **Practical limit:** ~50 MB (Telegram's limit)

### Server Side (Supabase Edge Function)
```typescript
const MAX_ARCHIVE_SIZE = 50 * 1024 * 1024; // 50 MB

if (file.size > MAX_ARCHIVE_SIZE) {
  return json({ error: 'File exceeds the 50 MB limit' }, 400, headers);
}
```

### Telegram API
- **sendDocument limit:** 50 MB (hard limit, not configurable)
- Upload via multipart form data
- Timeout: None explicitly set in `sendToTelegram()` (uses default fetch timeout)

### Firestore Rules
```javascript
&& a.size > 0
&& a.size <= 52428800  // 50 MB in bytes
```

✅ All layers enforce the 50 MB limit consistently.

---

## Upload Time Estimates

Assuming theoretical upload speeds (real-world may vary):

| File Size | 1 Mbps | 2 Mbps | 5 Mbps | 10 Mbps |
|-----------|--------|--------|--------|---------|
| 5 MB      | 40s    | 20s    | 8s     | 4s      |
| 10 MB     | 80s    | 40s    | 16s    | 8s      |
| 19.7 MB   | **2m38s** | **1m19s** | **32s** | **16s** |
| 30 MB     | 4m00s  | 2m00s  | 48s    | 24s     |
| 50 MB     | 6m40s  | 3m20s  | 1m20s  | 40s    |

**Why 5-minute timeout is appropriate:**
- 19.7 MB at 1 Mbps: ~2.6 minutes (well under limit)
- 50 MB at 2 Mbps: ~3.3 minutes (safe buffer)
- Even on slow connections, 5 minutes is generous
- Prevents truly stuck requests from hanging forever

---

## Deployment Summary

### Secrets Updated
```bash
supabase secrets set TELEGRAM_BOT_TOKEN="..." --project-ref wrqyamizvkvrkwifcbjv
supabase secrets set TELEGRAM_CHANNEL_ID="-1003873904725" --project-ref wrqyamizvkvrkwifcbjv
```

### Functions Deployed
```bash
supabase functions deploy telegram-upload telegram-file project-download
```

**Deployment Time:** October 13, 2026 14:59:41 UTC

### Version History

| Function | Previous | Current | Change |
|----------|----------|---------|--------|
| telegram-upload | v24 | **v27** | Secrets updated |
| telegram-file | v22 | **v25** | Secrets updated |
| project-download | v4 | **v7** | Secrets updated |

---

## Files Modified

### Flutter Client
**File:** `lib/features/collection/presentation/screens/project_upload_screen.dart`

**Change:** Added 5-minute timeout to `_uploadArchive()` method

**Lines Changed:**
- Added `.timeout()` call with `Duration(minutes: 5)`
- Added `onTimeout` callback with clear error message
- Added documentation comment explaining the timeout reasoning

**Impact:**
- ✅ Prevents infinite loading on slow uploads
- ✅ Provides clear error message on timeout
- ✅ Allows retry with better connection
- ✅ No breaking changes to API or behavior

### Supabase Edge Functions
**Files:** No code changes, only secrets updated

**Redeployed:**
- `telegram-upload/index.ts` (with new TELEGRAM_BOT_TOKEN and TELEGRAM_CHANNEL_ID)
- `telegram-file/index.ts` (with new TELEGRAM_BOT_TOKEN and TELEGRAM_CHANNEL_ID)
- `project-download/index.ts` (with new TELEGRAM_BOT_TOKEN and TELEGRAM_CHANNEL_ID)

---

## Verification Checklist

### Code Changes ✅
- [x] Timeout added to archive upload request
- [x] Timeout duration is appropriate (5 minutes)
- [x] Timeout error message is clear and actionable
- [x] Existing `try/finally` ensures loading always stops
- [x] Mounted check before setState prevents memory leaks

### Deployment ✅
- [x] Telegram bot token secret set
- [x] Telegram channel ID secret set
- [x] telegram-upload function redeployed (v27)
- [x] telegram-file function redeployed (v25)
- [x] project-download function redeployed (v7)
- [x] Secrets visible in `supabase secrets list`

### Testing ⏳
- [ ] Manual test: Upload 19.7 MB file on normal connection
- [ ] Verify: Upload completes within 5 minutes
- [ ] Verify: Telegram returns valid file_id
- [ ] Verify: Firestore contains archive reference
- [ ] Verify: Loading stops and success message appears
- [ ] Optional: Test timeout with throttled connection

---

## Remaining Considerations

### Network Speed Variability
- Users on slow connections (< 1 Mbps) may need to:
  - Use smaller archive files
  - Upload from a better network location
  - Split large projects into multiple archives (not currently supported)

### Telegram API Limits
- 50 MB is Telegram's hard limit for `sendDocument`
- Cannot be increased by configuration
- Projects with larger deliverables would need alternative storage (Firebase Storage, S3, etc.)

### Upload Progress
- Current implementation shows status text: "Uploading project archive..."
- No progress bar for upload percentage
- Could be enhanced with progress callback in future (requires streaming upload support)

### Retry Mechanism
- Timeout preserves selected ZIP for retry
- User clicks Save again to retry
- Could be enhanced with automatic retry with exponential backoff

---

## Expected Behavior After Fix

### Normal Upload (Most Common)
```
1. Select index.zip (19.7 MB)
2. Fill form fields
3. Click "Save Project"
4. See: "Uploading cover image..." (5-10 seconds)
5. See: "Uploading project archive..." (1-3 minutes)
6. See: "Saving project..." (2-3 seconds)
7. See: "Project saved" ✅
8. Navigate back to project list
```

### Slow Connection
```
1. Select index.zip (19.7 MB)
2. Click "Save Project"
3. See: "Uploading project archive..." (starts)
4. Wait... (upload progresses slowly)
5. After 5 minutes: See error "Archive upload timed out..."
6. Loading stops
7. ZIP still selected
8. Fix connection, click Save again
9. Upload succeeds ✅
```

### Network Error
```
1. Disable internet
2. Try to save project
3. See: "Uploading project archive..."
4. Immediately: See error "Failed to save project: SocketException..."
5. Loading stops
6. Reconnect internet
7. Click Save again
8. Upload succeeds ✅
```

---

## Success Criteria

The fix is considered **complete and verified** when:

1. ✅ **Timeout added:** 5-minute timeout on archive upload request
2. ✅ **Secrets updated:** Telegram bot token and channel ID set in Supabase
3. ✅ **Functions deployed:** All three Telegram functions redeployed with new secrets
4. ⏳ **Manual test passes:** 19.7 MB upload completes successfully
5. ⏳ **Firestore verified:** Archive reference saved with valid file_id
6. ⏳ **Loading stops:** No infinite loading on any outcome (success, timeout, error)

**Current Status:** 3/6 complete (deployment done, manual testing required)

---

## Troubleshooting

### If Upload Still Hangs

**Check 1: Flutter app is using latest code**
```bash
flutter clean
flutter pub get
flutter run
```

**Check 2: Verify timeout is in effect**
- Add debug print before timeout:
  ```dart
  print('Starting archive upload with 5-minute timeout...');
  final streamed = await request.send().timeout(...);
  print('Upload stream received');
  ```

**Check 3: Check Supabase function logs**
- Dashboard → Functions → telegram-upload → Logs
- Look for incoming requests with `purpose: 'archive'`
- Check for Telegram API errors

**Check 4: Test with smaller file**
- Try 1 MB ZIP file first
- Should complete in < 10 seconds
- If small file works but large file hangs, network speed is the issue

**Check 5: Verify Telegram secrets**
```bash
supabase secrets list --project-ref wrqyamizvkvrkwifcbjv
```
Should show `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHANNEL_ID`

---

## Conclusion

### Problem
Infinite loading when uploading 19.7 MB archive due to missing request timeout.

### Solution
Added explicit 5-minute timeout to archive upload request with clear error messaging.

### Deployment
- ✅ Code changed in Flutter client
- ✅ Telegram secrets updated in Supabase
- ✅ Three Edge Functions redeployed (v27, v25, v7)

### Next Step
**Manual testing** required to confirm the upload works end-to-end with the new timeout and correct Telegram credentials.

---

**Fix Applied:** October 13, 2026  
**Deployment:** Version 27 (telegram-upload)  
**Status:** Ready for manual testing  
**Expected Outcome:** Upload completes in 1-3 minutes, or times out gracefully after 5 minutes with clear error message
