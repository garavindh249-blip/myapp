/**
 * Test script for archive upload to telegram-upload Edge Function
 * 
 * Tests the complete flow:
 * 1. Create a test ZIP file
 * 2. Get Firebase auth token (simulating Flutter client)
 * 3. Upload with purpose='archive'
 * 4. Verify Telegram returns valid file_id
 */

import { readFileSync, writeFileSync } from 'fs';
import { createReadStream } from 'fs';
import FormData from 'form-data';
import fetch from 'node-fetch';

const SUPABASE_URL = 'https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1';
const FUNCTION_URL = `${SUPABASE_URL}/telegram-upload`;

// Test configuration
const TEST_CONFIG = {
  // This should be replaced with actual Firebase auth token for the owner account
  // In real Flutter app, this comes from: await FirebaseAuth.instance.currentUser.getIdToken()
  authToken: process.env.FIREBASE_AUTH_TOKEN || '',
  
  // Test file path
  testZipPath: './test_archive.zip',
};

/**
 * Test 1: Upload archive with valid auth and purpose='archive'
 */
async function testArchiveUpload() {
  console.log('\n=== Test 1: Archive Upload (purpose=archive) ===');
  
  if (!TEST_CONFIG.authToken) {
    console.error('❌ FIREBASE_AUTH_TOKEN environment variable not set');
    console.log('To get token:');
    console.log('1. Run Flutter app in debug mode');
    console.log('2. Add print(await FirebaseAuth.instance.currentUser.getIdToken())');
    console.log('3. Copy the token and set: $env:FIREBASE_AUTH_TOKEN="<token>"');
    return { success: false, error: 'No auth token' };
  }

  try {
    // Read the test ZIP file
    const zipBuffer = readFileSync(TEST_CONFIG.testZipPath);
    console.log(`📦 Test file size: ${zipBuffer.length} bytes (${(zipBuffer.length / 1024 / 1024).toFixed(2)} MB)`);

    // Create multipart form data
    const form = new FormData();
    form.append('purpose', 'archive');
    form.append('file', zipBuffer, {
      filename: 'test_index.zip',
      contentType: 'application/zip',
    });

    console.log('📤 Uploading to:', FUNCTION_URL);
    console.log('   Purpose: archive');
    console.log('   Authorization: Bearer <token>');

    // Send request
    const response = await fetch(FUNCTION_URL, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${TEST_CONFIG.authToken}`,
        ...form.getHeaders(),
      },
      body: form,
    });

    const responseText = await response.text();
    console.log(`📥 Response status: ${response.status} ${response.statusText}`);
    
    let responseData;
    try {
      responseData = JSON.parse(responseText);
      console.log('📄 Response body:', JSON.stringify(responseData, null, 2));
    } catch (e) {
      console.log('📄 Response body (raw):', responseText);
    }

    if (response.status === 200) {
      console.log('✅ Archive upload succeeded!');
      if (responseData?.fileId) {
        console.log(`   Telegram file_id: ${responseData.fileId.substring(0, 50)}...`);
        return { success: true, fileId: responseData.fileId };
      } else {
        console.log('⚠️  Warning: No fileId in response');
        return { success: false, error: 'No fileId in response' };
      }
    } else {
      console.log(`❌ Archive upload failed: ${response.status}`);
      return { success: false, error: responseData?.error || responseText };
    }
  } catch (error) {
    console.error('❌ Exception during upload:', error.message);
    return { success: false, error: error.message };
  }
}

/**
 * Test 2: Upload with purpose='project' to verify existing functionality
 */
async function testProjectImageUpload() {
  console.log('\n=== Test 2: Project Image Upload (purpose=project) ===');
  
  if (!TEST_CONFIG.authToken) {
    console.error('❌ FIREBASE_AUTH_TOKEN not set');
    return { success: false, error: 'No auth token' };
  }

  try {
    // Create a small test image (1x1 PNG)
    const pngBuffer = Buffer.from([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
      0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
      0x89, 0x00, 0x00, 0x00, 0x0a, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
      0x42, 0x60, 0x82
    ]);

    const form = new FormData();
    form.append('purpose', 'project');
    form.append('file', pngBuffer, {
      filename: 'test.png',
      contentType: 'image/png',
    });

    console.log('📤 Uploading test image with purpose=project');

    const response = await fetch(FUNCTION_URL, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${TEST_CONFIG.authToken}`,
        ...form.getHeaders(),
      },
      body: form,
    });

    const responseText = await response.text();
    console.log(`📥 Response status: ${response.status} ${response.statusText}`);
    
    let responseData;
    try {
      responseData = JSON.parse(responseText);
      console.log('📄 Response body:', JSON.stringify(responseData, null, 2));
    } catch (e) {
      console.log('📄 Response body (raw):', responseText);
    }

    if (response.status === 200) {
      console.log('✅ Project image upload succeeded!');
      return { success: true, fileId: responseData?.fileId };
    } else {
      console.log(`❌ Project image upload failed: ${response.status}`);
      return { success: false, error: responseData?.error || responseText };
    }
  } catch (error) {
    console.error('❌ Exception during upload:', error.message);
    return { success: false, error: error.message };
  }
}

/**
 * Test 3: Upload without auth token
 */
async function testUnauthorizedUpload() {
  console.log('\n=== Test 3: Unauthorized Upload (no token) ===');
  
  try {
    const zipBuffer = readFileSync(TEST_CONFIG.testZipPath);
    const form = new FormData();
    form.append('purpose', 'archive');
    form.append('file', zipBuffer, {
      filename: 'test_index.zip',
      contentType: 'application/zip',
    });

    console.log('📤 Uploading without Authorization header');

    const response = await fetch(FUNCTION_URL, {
      method: 'POST',
      headers: {
        ...form.getHeaders(),
      },
      body: form,
    });

    const responseText = await response.text();
    console.log(`📥 Response status: ${response.status} ${response.statusText}`);
    
    let responseData;
    try {
      responseData = JSON.parse(responseText);
      console.log('📄 Response body:', JSON.stringify(responseData, null, 2));
    } catch (e) {
      console.log('📄 Response body (raw):', responseText);
    }

    if (response.status === 401 || response.status === 403) {
      console.log('✅ Correctly rejected unauthorized request');
      return { success: true, note: 'Authorization check working' };
    } else {
      console.log(`⚠️  Unexpected status: ${response.status} (expected 401/403)`);
      return { success: false, error: 'Authorization not enforced' };
    }
  } catch (error) {
    console.error('❌ Exception during test:', error.message);
    return { success: false, error: error.message };
  }
}

/**
 * Test 4: Upload with unknown purpose
 */
async function testUnknownPurpose() {
  console.log('\n=== Test 4: Unknown Purpose (should fail) ===');
  
  if (!TEST_CONFIG.authToken) {
    console.log('⏭️  Skipping (no auth token)');
    return { success: false, error: 'No auth token' };
  }

  try {
    const zipBuffer = readFileSync(TEST_CONFIG.testZipPath);
    const form = new FormData();
    form.append('purpose', 'invalid_purpose');
    form.append('file', zipBuffer, {
      filename: 'test.zip',
      contentType: 'application/zip',
    });

    console.log('📤 Uploading with purpose=invalid_purpose');

    const response = await fetch(FUNCTION_URL, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${TEST_CONFIG.authToken}`,
        ...form.getHeaders(),
      },
      body: form,
    });

    const responseText = await response.text();
    console.log(`📥 Response status: ${response.status} ${response.statusText}`);
    
    let responseData;
    try {
      responseData = JSON.parse(responseText);
      console.log('📄 Response body:', JSON.stringify(responseData, null, 2));
    } catch (e) {
      console.log('📄 Response body (raw):', responseText);
    }

    if (response.status === 400 && responseData?.error === 'Unknown purpose') {
      console.log('✅ Correctly rejected unknown purpose');
      return { success: true, note: 'Purpose validation working' };
    } else {
      console.log(`⚠️  Unexpected response`);
      return { success: false, error: 'Purpose validation may not be working' };
    }
  } catch (error) {
    console.error('❌ Exception during test:', error.message);
    return { success: false, error: error.message };
  }
}

/**
 * Main test runner
 */
async function runAllTests() {
  console.log('╔══════════════════════════════════════════════════════════════╗');
  console.log('║  Archive Upload Test Suite                                   ║');
  console.log('║  Testing Supabase Edge Function: telegram-upload             ║');
  console.log('╚══════════════════════════════════════════════════════════════╝');

  const results = {
    archiveUpload: await testArchiveUpload(),
    projectImageUpload: await testProjectImageUpload(),
    unauthorizedUpload: await testUnauthorizedUpload(),
    unknownPurpose: await testUnknownPurpose(),
  };

  console.log('\n╔══════════════════════════════════════════════════════════════╗');
  console.log('║  Test Results Summary                                         ║');
  console.log('╚══════════════════════════════════════════════════════════════╝');
  console.log(`Archive Upload (purpose=archive):     ${results.archiveUpload.success ? '✅ PASS' : '❌ FAIL'}`);
  console.log(`Project Image (purpose=project):      ${results.projectImageUpload.success ? '✅ PASS' : '❌ FAIL'}`);
  console.log(`Unauthorized Access:                  ${results.unauthorizedUpload.success ? '✅ PASS' : '❌ FAIL'}`);
  console.log(`Unknown Purpose Validation:           ${results.unknownPurpose.success ? '✅ PASS' : '❌ FAIL'}`);

  const passCount = Object.values(results).filter(r => r.success).length;
  const totalCount = Object.keys(results).length;

  console.log(`\n📊 Overall: ${passCount}/${totalCount} tests passed`);

  if (results.archiveUpload.success) {
    console.log('\n🎉 ARCHIVE UPLOAD FIX VERIFIED: purpose=archive is working!');
  } else {
    console.log('\n⚠️  ARCHIVE UPLOAD FIX INCOMPLETE: Issues detected');
    if (results.archiveUpload.error) {
      console.log(`   Error: ${results.archiveUpload.error}`);
    }
  }

  return results;
}

// Run tests if executed directly
if (import.meta.url === `file:///${process.argv[1].replace(/\\/g, '/')}`) {
  runAllTests().catch(console.error);
}

export { testArchiveUpload, testProjectImageUpload, testUnauthorizedUpload, testUnknownPurpose, runAllTests };
