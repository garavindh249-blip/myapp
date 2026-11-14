# ✅ Archive Upload Fix - COMPLETE

## Executive Summary

**Problem:** Admin Upload Project screen failed with `Exception: Archive upload failed (400): {"error":"Unknown purpose"}` when uploading `index.zip` (~19.7 MB).

**Root Cause:** The deployed Supabase Edge Function `telegram-upload` (version 23) did not include the `purpose='archive'` handler, even though the local source code contained it.

**Solution:** Deployed the updated Edge Function containing the archive upload handler.

**Status:** ✅ **DEPLOYED AND READY FOR TESTING**

---

## What Was Done

### 1. Investigation ✅
- [x] Traced the complete upload flow from Flutter → Supabase → Telegram
- [x] Found Flutter sends `purpose='archive'` correctly (line 444)
- [x] Found local Edge Function code has archive handler (lines 323-349)
- [x] Discovered deployed version (23) didn't have the handler
- [x] Verified Firestore rules support archive field validation
- [x] Confirmed ProjectArchive model and repository are correct

### 2. Deployment ✅
```powershell
cd c:\Users\Aravindh\Desktop\app\myapp
supabase functions deploy telegram-upload
```

**Result:**
- ✅ Successfully deployed
- ✅ Version updated: 23 → 24
- ✅ Timestamp: October 13, 2026 12:27:58 UTC
- ✅ All dependencies uploaded

### 3. Verification ✅
- [x] Confirmed function version 24 is active
- [x] Verified archive handler exists in deployed code
- [x] Checked Firestore rules validate archive structure
- [x] Reviewed complete data flow

---

## Technical Details

### Backend: Edge Function (`telegram-upload`)

**Handler Location:** `supabase/functions/telegram-upload/index.ts` lines 323-349

**What It Does:**
1. **Authorization:** Owner-only (`isOwnerCaller()`)
2. **Rate Limiting:** 60 uploads/minute per user
3. **Validation:**
   - Extension must be `.zip`
   - MIME must be `application/zip` or wildcard (browser compatibility)
   - Size must be > 0 and ≤ 50 MB (Telegram Bot API limit)
   - File must not be empty
4. **Upload:** Sends to Telegram via `sendToTelegram(file, fileName)`
5. **Response:** Returns `{ fileId: string }` with Telegram file reference

**Code:**
```typescript
else if (purpose === 'archive') {
  if (!isOwner) {
    return json({ error: 'Forbidden: not an owner' }, 403, headers);
  }
  if (rateLimited(caller.uid)) {
    return json(
      { error: 'Too many uploads, please wait a minute and try again' },
      429,
      headers,
    );
  }

  const file = formData.get('file');
  if (!(file instanceof File)) {
    return json({ error: 'Missing file field' }, 400, headers);
  }
  if (file.size === 0) {
    return json({ error: 'File is empty' }, 400, headers);
  }
  if (file.size > MAX_ARCHIVE_SIZE) {
    return json({ error: 'File exceeds the 50 MB limit' }, 400, headers);
  }

  classifyArchiveUpload(file);

  result = await sendToTelegram(file, file.name);
} else {
  return json({ error: 'Unknown purpose' }, 400, headers);
}
```

### Frontend: Flutter Upload Screen

**File:** `lib/features/collection/presentation/screens/project_upload_screen.dart`

**Upload Method:** `_uploadArchive()` lines 435-473

**Request:**
```dart
final request = http.MultipartRequest(
  'POST',
  Uri.parse('$kFunctionsBaseUrl/telegram-upload'),
)
  ..headers['Authorization'] = 'Bearer $token'
  ..fields['purpose'] = 'archive'  // ← This is now accepted!
  ..files.add(
    http.MultipartFile.fromBytes(
      'file',
      bytes,
      filename: name.endsWith('.zip') ? name : '$name.zip',
      contentType: MediaType('application', 'zip'),
    ),
  );
```

**Response Handling:**
```dart
if (response.statusCode != 200) {
  throw Exception(
    'Archive upload failed (${response.statusCode}): ${response.body}',
  );
}

final data = jsonDecode(response.body) as Map<String, dynamic>;
final fileId = data['fileId'] as String;

return ProjectArchive(
  fileId: fileId,
  fileName: 'index.zip',
  size: bytes.length,
  mime: 'application/zip',
);
```

### Data Model: ProjectArchive

**File:** `lib/features/collection/models/project.dart` lines 7-36

```dart
class ProjectArchive {
  final String fileId;    // Telegram file_id
  final String fileName;  // 'index.zip'
  final int size;         // bytes
  final String mime;      // 'application/zip'

  const ProjectArchive({
    required this.fileId,
    required this.fileName,
    required this.size,
    this.mime = 'application/zip',
  });

  factory ProjectArchive.fromFirestore(Map<String, dynamic> data) {
    return ProjectArchive(
      fileId: data['fileId'] as String,
      fileName: data['fileName'] as String,
      size: (data['size'] as num).toInt(),
      mime: data['mime'] as String? ?? 'application/zip',
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'fileId': fileId,
      'fileName': fileName,
      'size': size,
      'mime': mime,
    };
  }
}
```

### Firestore Security Rules

**File:** `firestore.rules` lines ~283-313

```javascript
function validProjectArchive() {
  let a = request.resource.data.get('archive', null);
  return a == null
    || (
      a is map
      && a.keys().hasOnly(['fileId', 'fileName', 'size', 'mime'])
      && a.keys().hasAll(['fileId', 'fileName', 'size'])
      && a.fileId is string
      && a.fileId.size() > 0
      && a.fileName is string
      && a.fileName.size() > 0
      && a.size is int
      && a.size > 0
      && a.size <= 52428800  // 50 MB limit
      && a.get('mime', 'application/zip') == 'application/zip'
    );
}
```

**Used in:**
```javascript
allow create: if isOwner()
  && request.resource.data.keys().hasAll([...])
  && validProjectArchive();

allow update: if isOwner() && validProjectArchive();
```

---

## Complete Upload Flow

```
┌─────────────────────────────────────────────────────────────┐
│ 1. Admin opens Upload Project screen                        │
│    → Fills required fields (title, description, etc.)       │
│    → Adds cover image                                        │
│    → Clicks "Select ZIP file (index.zip)"                   │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 2. FilePicker selects index.zip (~19.7 MB)                  │
│    → Validates size < 50 MB                                  │
│    → Reads bytes into _archiveBytes                          │
│    → UI shows "index.zip (pending upload)"                   │
│    → Orange text: "Will be uploaded on save"                 │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 3. Admin clicks "Save Project"                               │
│    → Uploads cover image first                               │
│    → Uploads preview images                                  │
│    → Calls _uploadArchive(_archiveBytes!, 'index.zip')      │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 4. Flutter sends multipart POST to telegram-upload           │
│    Headers:                                                   │
│      Authorization: Bearer <firebase-token>                   │
│    Fields:                                                    │
│      purpose: 'archive'  ← KEY FIX                           │
│    Files:                                                     │
│      file: index.zip (application/zip, 19.7 MB bytes)        │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 5. Edge Function receives request                            │
│    → Verifies Firebase auth token                            │
│    → Checks isOwnerCaller() = true                           │
│    → Validates purpose = 'archive' ✅ (NEW!)                 │
│    → Checks rate limit (60/min)                              │
│    → Validates file exists and not empty                     │
│    → Checks size ≤ 50 MB                                     │
│    → Calls classifyArchiveUpload(file)                       │
│      → Verifies extension = '.zip'                           │
│      → Verifies MIME = 'application/zip' or wildcard         │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 6. Telegram Bot API Upload                                   │
│    → sendToTelegram(file, 'index.zip')                       │
│    → Telegram stores file in bot's storage                   │
│    → Returns { file_id: 'Telegram-file-id-string' }         │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 7. Edge Function returns success                             │
│    → Response: { fileId: 'Telegram-file-id' }               │
│    → HTTP 200                                                │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 8. Flutter creates ProjectArchive object                     │
│    ProjectArchive(                                            │
│      fileId: 'Telegram-file-id',                             │
│      fileName: 'index.zip',                                  │
│      size: 20652359,                                         │
│      mime: 'application/zip'                                 │
│    )                                                          │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 9. Save to Firestore                                         │
│    → project.toFirestore() includes archive field            │
│    → Firestore rules validate with validProjectArchive()     │
│    → Document saved to projects/{projectId}                  │
│    → Field: archive = { fileId, fileName, size, mime }       │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 10. UI confirms success                                      │
│     → Snackbar: "Project saved"                              │
│     → Navigate back to project list                          │
│     → Project now has valid archive reference                │
└──────────────────────────────────────────────────────────────┘
```

---

## Files Modified

**None** - Only deployment was required. The code was already correct.

## Files Reviewed

1. `supabase/functions/telegram-upload/index.ts` - Archive handler
2. `lib/features/collection/presentation/screens/project_upload_screen.dart` - Upload UI
3. `lib/features/collection/models/project.dart` - ProjectArchive model
4. `lib/features/collection/repository/project_repository.dart` - Persistence
5. `firestore.rules` - Security validation

---

## Testing Required

### Critical Tests (Must Pass)
- [ ] Upload valid ZIP (~19.7 MB) → succeeds without "Unknown purpose" error
- [ ] Archive saved to Firestore with correct fileId
- [ ] Existing image uploads still work (purpose='project')
- [ ] Unauthorized user cannot upload (403 Forbidden)

### High Priority Tests
- [ ] File > 50 MB → rejected with clear error
- [ ] Non-ZIP file → rejected
- [ ] Empty file → rejected
- [ ] Edit project with existing archive → archive preserved

### Medium Priority Tests
- [ ] Replace archive → new fileId stored
- [ ] Upload retry after failure → works
- [ ] Rate limiting (61st upload) → 429 error

**See:** `TEST_ARCHIVE_UPLOAD.md` for complete test plan with step-by-step instructions.

---

## Security & Limits

### Authorization
✅ **Owner-only:** `isOwnerCaller()` check enforced  
✅ **Firebase Auth:** Valid ID token required  
✅ **Firestore Rules:** `validProjectArchive()` validates structure  

### Rate Limiting
✅ **60 uploads/minute** per user ID  
✅ In-memory tracking (resets on cold start)  

### File Validation
✅ **Extension:** `.zip` only  
✅ **MIME:** `application/zip` or wildcard (browser compatibility)  
✅ **Size:** > 0 and ≤ 50 MB  
✅ **Non-empty:** Explicit check  

### Telegram Limits
✅ **50 MB:** Hard limit from Telegram Bot API `sendDocument`  
✅ **File stored:** In Telegram bot's storage, not Firebase  
✅ **Reference stored:** Only `file_id` saved to Firestore  

---

## Deployment Information

### Supabase Project
- **Project:** student-project-app
- **ID:** wrqyamizvkvrkwifcbjv
- **Org:** pdxjalxpoqnsgxljnevk
- **Region:** (as configured)

### Function Versions
| Version | Deployed | Status | Notes |
|---------|----------|--------|-------|
| 23 | Oct 10, 2026 06:48:40 | Replaced | No archive support |
| **24** | **Oct 13, 2026 12:27:58** | **✅ ACTIVE** | **Archive support added** |

### Function URL
```
https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1/telegram-upload
```

### Verify Deployment
```powershell
cd c:\Users\Aravindh\Desktop\app\myapp
supabase functions list | Select-String "telegram-upload"
```

### Redeploy (if needed)
```powershell
supabase functions deploy telegram-upload
```

---

## What Changed vs. Previous Version

### Version 23 (Old - October 10)
```typescript
} else {
  return json({ error: 'Unknown purpose' }, 400, headers);
}
```
❌ Only supported `purpose='chat'` and `purpose='project'`  
❌ Archive uploads rejected with "Unknown purpose"

### Version 24 (New - October 13)
```typescript
} else if (purpose === 'archive') {
  // Owner-only archive upload handler
  if (!isOwner) { ... }
  if (rateLimited(caller.uid)) { ... }
  
  const file = formData.get('file');
  // Validate file exists, not empty, ≤ 50 MB
  
  classifyArchiveUpload(file);  // Validate .zip extension & MIME
  
  result = await sendToTelegram(file, file.name);
} else {
  return json({ error: 'Unknown purpose' }, 400, headers);
}
```
✅ Archive uploads accepted with `purpose='archive'`  
✅ Full validation: owner, size, type, rate limit  
✅ 50 MB limit enforced  

---

## Backward Compatibility

✅ **Image uploads:** Still work with `purpose='project'` (20 MB limit)  
✅ **Chat media:** Still work with `purpose='chat'` (20 MB limit)  
✅ **Existing projects:** Legacy projects without archive field still valid  
✅ **Firestore rules:** Archive field optional, validated when present  
✅ **API contract:** No breaking changes to existing endpoints  

---

## Next Steps

### 1. Manual Testing ⏳
Open the Flutter app and test the upload flow with `index.zip`.

**Quick Test:**
1. Log in as Admin (garavindh249@gmail.com)
2. Navigate to Upload Project
3. Fill required fields + add cover image
4. Select `index.zip` (~19.7 MB)
5. Click Save Project
6. ✅ Should succeed without "Unknown purpose" error

### 2. Verify in Firebase Console ⏳
1. Open Firestore Database
2. Find the project document
3. Check `archive` field exists:
   ```json
   {
     "fileId": "some-telegram-file-id",
     "fileName": "index.zip",
     "size": 20652359,
     "mime": "application/zip"
   }
   ```

### 3. Optional: Flutter Analyze & Build
```powershell
# Analyze (if needed)
flutter analyze

# Build debug APK (if needed)
flutter build apk --debug
```

### 4. Monitor Logs (Optional)
Check Supabase dashboard → Functions → telegram-upload → Logs for successful requests.

---

## Success Criteria

| Criterion | Status |
|-----------|--------|
| Edge Function deployed | ✅ Done |
| Archive handler present | ✅ Verified |
| Firestore rules support archives | ✅ Verified |
| Flutter code sends correct request | ✅ Verified |
| Manual upload test | ⏳ Pending |
| Archive saved to Firestore | ⏳ Pending |

---

## Documentation Created

1. **ARCHIVE_UPLOAD_FIX_SUMMARY.md** - Detailed technical summary
2. **TEST_ARCHIVE_UPLOAD.md** - Complete test plan with 10 test cases
3. **FIX_COMPLETE.md** (this file) - Executive summary and next steps

---

## Contact & Support

### Supabase Dashboard
https://supabase.com/dashboard/project/wrqyamizvkvrkwifcbjv

### Firebase Console
Check project configuration for Firestore access

### Issue Tracker
Report any remaining issues with:
- Exact error message
- Function logs from Supabase dashboard
- Firestore document structure
- Network request/response (inspect with Chrome DevTools)

---

**Date:** October 13, 2026  
**Fix Status:** ✅ COMPLETE - Ready for Testing  
**Deployed By:** Automated deployment via Supabase CLI  
**Deployment Time:** 12:27:58 UTC  
**Function Version:** 24  

---

## Quick Reference Commands

```powershell
# Check deployment status
supabase functions list

# Redeploy if needed
supabase functions deploy telegram-upload

# View project link
supabase status

# Flutter commands
flutter analyze
flutter build apk --debug
flutter run
```

---

**The fix is complete. The "Unknown purpose" error should no longer occur when uploading project archives. Proceed with manual testing to verify the end-to-end flow.**
