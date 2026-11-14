#!/bin/bash

# Test script for Buy flow verification
# This helps test the automatic ZIP card functionality

echo "=== Buy Flow Test - Version 8 ==="
echo "Date: $(date)"
echo ""

# 1. Clean and rebuild
echo "Step 1: Cleaning and building..."
flutter clean
flutter pub get

echo ""
echo "Step 2: Running app in debug mode..."
echo "Launching Flutter app. Look for these logs:"
echo ""
echo "EXPECTED LOGS WHEN BUY IS CLICKED:"
echo "[BUY] Requesting auto-reply for project: {projectId}"
echo "[BUY] chatId: {studentUid}"
echo "[BUY] messageId: buy_{projectId}"
echo "[requestAutoReply] Sending request: chatId=..., messageId=..., projectId=..."
echo "[requestAutoReply] Response status: 200"
echo "[requestAutoReply] Response body: {\"ok\":true,\"created\":true,\"messageId\":\"autoBuy_...\"}"
echo "[BUY] Auto-reply request completed successfully"
echo ""
echo "EXPECTED ERRORS (if any):"
echo "[BUY] Auto-reply request failed: ..."
echo "[requestAutoReply] ERROR: Non-200 status code: ..."
echo "[requestAutoReply] Exception: ..."
echo ""

echo "Step 3: Test procedure:"
echo "1. Login as STUDENT (not owner)"
echo "2. Browse projects"
echo "3. Find project with uploaded ZIP"
echo "4. Click BUY button"
echo "5. Verify: ZIP card appears immediately"
echo "6. Verify: No need to send message first"
echo ""

echo "Step 4: Check Firebase console:"
echo "1. Go to Firebase Console"
echo "2. Navigate to Firestore"
echo "3. Check for document: chats/{studentUid}"
echo "4. Check for message: chats/{studentUid}/messages/autoBuy_{projectId}"
echo "5. Verify fields: senderRole='system', type='system', projectId='{projectId}'"
echo ""

echo "=== Notes ==="
echo "- Chat document may not exist before Buy (that's OK - our fix handles it)"
echo "- Push notifications may fail (separate issue)"
echo "- ZIP card should appear regardless of notification status"
echo ""

# Run flutter (commented out - can be enabled)
# flutter run