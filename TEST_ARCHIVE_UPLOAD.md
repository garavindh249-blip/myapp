# Test Plan: Archive Upload Feature

## Prerequisites
- Flutter app built and running
- Admin/Owner account logged in
- Test ZIP file ready (preferably ~19.7 MB like the reported case)

## Test Case 1: Successful Archive Upload ✅

**Steps:**
1. Open the Flutter app as Admin
2. Navigate to Upload Project (or Edit Project)
3. Fill in all required fields (title, description, category, etc.)
4. Add a cover image
5. Scroll to "Project Archive (ZIP Deliverable)" section
6. Click "Select ZIP file (index.zip)"
7. Choose your test `index.zip` file (~19.7 MB)
8. Verify UI shows:
   - File name: "index.zip (pending upload)"
   - File size: "19.7 MB" (or actual size)
   - Warning text: "Will be uploaded on save"
9. Click "Save Project" button
10. Watch for status messages:
    - "Uploading cover image..."
    - "Uploading project archive..."
    - "Saving project..."
    - "Project saved"

**Expected Results:**
- ✅ No "Unknown purpose" error
- ✅ Upload completes successfully
- ✅ Success snackbar appears
- ✅ Project saved to Firestore

**Verification:**
1. Open Firebase Console → Firestore
2. Navigate to `projects/{projectId}`
3. Verify `archive` field exists with:
   ```json
   {
     "fileId": "some-telegram-file-id",
     "fileName": "index.zip",
     "size": 20652359,
     "mime": "application/zip"
   }
   ```

## Test Case 2: File Too Large (> 50 MB) 🔴

**Steps:**
1. Open Upload Project screen
2. Try to select a ZIP file larger than 50 MB

**Expected Results:**
- ❌ Error message: "File too large. Maximum size is 50 MB (X bytes)"
- File not selected
- Can try again with smaller file

## Test Case 3: Wrong File Type 🔴

**Steps:**
1. Open Upload Project screen
2. Try to select a non-ZIP file (e.g., .pdf, .txt, .rar)

**Expected Results:**
- File picker should only show `.zip` files
- If somehow other types are selected, backend should reject with:
  - "Only .zip archives are accepted"

## Test Case 4: Upload Retry After Failure 🔄

**Steps:**
1. Simulate network failure (disable internet)
2. Try to save project with pending archive
3. Observe error message
4. Re-enable internet
5. Click "Retry" button or save again

**Expected Results:**
- ✅ Original file selection preserved
- ✅ Retry button appears
- ✅ Second attempt succeeds

## Test Case 5: Unauthorized User 🔒

**Steps:**
1. Log out admin account
2. Log in as regular student/non-owner user
3. Somehow attempt archive upload (if UI allows)

**Expected Results:**
- ❌ Backend returns 403 Forbidden
- Error: "Forbidden: not an owner"

## Test Case 6: Empty File 🔴

**Steps:**
1. Create an empty ZIP file (0 bytes)
2. Try to upload it

**Expected Results:**
- ❌ Error: "File is empty"

## Test Case 7: Edit Existing Project with Archive 📝

**Steps:**
1. Create project with archive
2. Save successfully
3. Edit the same project
4. Verify archive appears as:
   - "index.zip" (not "pending upload")
   - Correct size shown
   - No orange warning text
5. Make other changes (e.g., update title)
6. Save project again

**Expected Results:**
- ✅ Archive not re-uploaded (reused from previous save)
- ✅ Changes saved successfully
- ✅ Archive reference preserved in Firestore

## Test Case 8: Replace Existing Archive 🔄

**Steps:**
1. Edit project that already has an archive
2. Click "Remove" (X button) on current archive
3. Select a different ZIP file
4. Save project

**Expected Results:**
- ✅ New archive uploaded
- ✅ New fileId stored in Firestore
- ✅ Old archive detached (Telegram file not deleted, per design)

## Test Case 9: Rate Limiting ⏱️

**Steps:**
1. Rapidly attempt 61+ archive uploads within 1 minute

**Expected Results:**
- After 60 uploads: Error "Too many uploads, please wait a minute and try again"
- HTTP 429 status
- Can retry after 1 minute window passes

## Test Case 10: Existing Image Uploads Still Work 🖼️

**Steps:**
1. Open Upload Project screen
2. Upload cover image (JPEG/PNG)
3. Upload preview images
4. Do NOT upload archive
5. Save project

**Expected Results:**
- ✅ Images upload successfully with `purpose='project'`
- ✅ No interference with archive functionality
- ✅ 20 MB limit enforced for images (different from 50 MB archive limit)

## Automated Testing (Optional)

### Unit Test: Purpose Validation
```dart
test('telegram-upload accepts archive purpose', () async {
  final response = await uploadToTelegram(
    file: zipBytes,
    purpose: 'archive',
    authToken: adminToken,
  );
  
  expect(response.statusCode, 200);
  expect(response.body, contains('fileId'));
});
```

### Integration Test: Full Flow
```dart
testWidgets('archive upload flow', (tester) async {
  await tester.pumpWidget(MyApp());
  
  // Navigate to upload screen
  await tester.tap(find.text('Upload Project'));
  await tester.pumpAndSettle();
  
  // Fill form
  await tester.enterText(find.byKey(Key('title')), 'Test Project');
  // ... fill other fields ...
  
  // Mock file picker to return test ZIP
  when(mockFilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['zip']))
      .thenAnswer((_) async => MockFilePickerResult(testZipBytes));
  
  await tester.tap(find.text('Select ZIP file'));
  await tester.pumpAndSettle();
  
  // Verify UI shows pending
  expect(find.text('index.zip (pending upload)'), findsOneWidget);
  expect(find.text('Will be uploaded on save'), findsOneWidget);
  
  // Save
  await tester.tap(find.text('Save Project'));
  await tester.pumpAndSettle();
  
  // Verify success
  expect(find.text('Project saved'), findsOneWidget);
  
  // Verify Firestore
  final project = await getProjectFromFirestore(projectId);
  expect(project.archive, isNotNull);
  expect(project.archive!.fileName, 'index.zip');
});
```

## Manual Verification Steps

### In Firebase Console:
1. Open Firestore Database
2. Navigate to `projects` collection
3. Find your test project document
4. Verify `archive` field structure:
   - `fileId` (string) - Telegram file_id
   - `fileName` (string) - "index.zip"
   - `size` (number) - file size in bytes
   - `mime` (string) - "application/zip"

### In Supabase Dashboard:
1. Go to https://supabase.com/dashboard/project/wrqyamizvkvrkwifcbjv/functions
2. Click on `telegram-upload` function
3. Check Logs tab for recent requests
4. Look for successful 200 responses with `purpose: 'archive'`
5. Verify no 400 "Unknown purpose" errors

## Quick Command Reference

### Check deployed function version:
```powershell
cd c:\Users\Aravindh\Desktop\app\myapp
supabase functions list | Select-String "telegram-upload"
```

### Redeploy if needed:
```powershell
supabase functions deploy telegram-upload
```

### Flutter analyze:
```powershell
flutter analyze
```

### Build debug APK:
```powershell
flutter build apk --debug
```

## Success Criteria Summary

| Test Case | Status | Priority |
|-----------|--------|----------|
| Successful upload | ⏳ | 🔴 Critical |
| File too large | ⏳ | 🟡 High |
| Wrong file type | ⏳ | 🟡 High |
| Upload retry | ⏳ | 🟢 Medium |
| Unauthorized user | ⏳ | 🔴 Critical |
| Empty file | ⏳ | 🟡 High |
| Edit with archive | ⏳ | 🟡 High |
| Replace archive | ⏳ | 🟢 Medium |
| Rate limiting | ⏳ | 🟢 Low |
| Image uploads work | ⏳ | 🔴 Critical |

Legend:
- ⏳ Not tested yet
- ✅ Passed
- ❌ Failed
- 🔴 Critical - Must pass
- 🟡 High - Should pass
- 🟢 Medium/Low - Nice to have

---

**Next Step:** Run Test Case 1 (Successful Archive Upload) to verify the fix works end-to-end.
