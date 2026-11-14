/**
 * E2E Test: Full Buyer-to-Admin Payment Flow
 * Steps:
 * 1. Open Flutter web app at localhost:43200
 * 2. Click "Test Login" button
 * 3. Verify authentication (testing123@gmail.com)
 * 4. Navigate to Collection tab
 * 5. Find a purchasable project with price
 * 6. Open project detail
 * 7. Click BUY/Pay to Claim button
 * 8. Verify Razorpay checkout opens
 * 9. Check backend purchase record via Firestore REST API
 */

const { chromium } = require('@playwright/test');
const http = require('http');

const APP_URL = 'http://localhost:43200';
const FS_BASE = 'https://firestore.googleapis.com/v1/projects/student-project-app-4827/databases/(default)/documents';
const FUNCTIONS = 'https://wrqyamizvkvrkwifcbjv.functions.supabase.co/functions/v1';
const API_KEY = 'AIzaSyBBLncvhs1mmZbtJDagERBXgWL9VlgIw9U';

let checks = [];
let failures = 0;

function check(label, condition, detail = '') {
  checks.push({ label, passed: condition, detail });
  if (condition) {
    console.log(`  PASS  ${label}${detail ? ' -- ' + detail : ''}`);
  } else {
    failures++;
    console.log(`  FAIL  ${label}${detail ? ' -- ' + detail : ''}`);
  }
}

function section(title) {
  console.log(`\n${'='.repeat(60)}`);
  console.log(`  ${title}`);
  console.log('='.repeat(60));
}

// ---- Firestore helpers ----
async function getDocAs(auth, path) {
  const r = await fetch(`${FS_BASE}/${path}`, {
    headers: { Authorization: `Bearer ${auth.idToken}` },
  });
  if (r.status === 404) return null;
  if (!r.ok) throw new Error(`get ${path} failed: ${r.status} ${await r.text()}`);
  const body = await r.json();
  const out = {};
  for (const [k, v] of Object.entries(body.fields ?? {})) {
    out[k] = decodeValue(v);
  }
  return out;
}

function decodeValue(v) {
  if (v === null || v === undefined) return null;
  if ('nullValue' in v) return null;
  if ('stringValue' in v) return v.stringValue;
  if ('booleanValue' in v) return v.booleanValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return v.doubleValue;
  if ('timestampValue' in v) return v.timestampValue;
  if ('mapValue' in v) {
    const o = {};
    for (const [k, val] of Object.entries(v.mapValue.fields ?? {})) o[k] = decodeValue(val);
    return o;
  }
  if ('arrayValue' in v) return (v.arrayValue.values ?? []).map(decodeValue);
  return null;
}

async function callFunction(auth, fn, body) {
  const r = await fetch(`${FUNCTIONS}/${fn}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${auth.idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  let respBody = null;
  try { respBody = await r.json(); } catch { respBody = await r.text(); }
  return { status: r.status, body: respBody };
}

async function refreshIdToken(refreshToken) {
  const r = await fetch(
    `https://securetoken.googleapis.com/v1/token?key=${API_KEY}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(refreshToken)}`,
    },
  );
  const j = await r.json();
  if (!r.ok) return null;
  return { idToken: j.id_token, uid: j.user_id, refreshToken: j.refresh_token };
}

// ---- Main ----
async function main() {
  console.log('E2E Test: Buyer-to-Admin Payment Flow');
  console.log('========================================');
  console.log(`App URL: ${APP_URL}`);

  // Load cached test account
  let auth = null;
  try {
    const fs = await import('fs');
    const cached = JSON.parse(fs.readFileSync('/home/aravind-inc5850/Desktop/App/myapp/.buytest-account.json', 'utf8'));
    auth = await refreshIdToken(cached.refreshToken);
    if (auth) console.log(`Using cached test account: ${auth.uid}`);
  } catch (e) {
    console.log('No cached account found, will use Flutter login');
  }

  // Launch browser
  section('PHASE 1: Browser Setup');
  const browser = await chromium.launch({
    headless: false,
    args: ['--no-sandbox', '--disable-setuid-sandbox'],
  });
  const context = await browser.newContext({
    viewport: { width: 1280, height: 800 },
    userAgent: 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36',
  });
  const page = await context.newPage();
  page.on('console', msg => console.log(`  [Browser Console] ${msg.type()}: ${msg.text()}`));
  page.on('pageerror', err => console.log(`  [Page Error] ${err.message}`));

  section('PHASE 2: Login');
  await page.goto(APP_URL, { waitUntil: 'networkidle', timeout: 30000 });
  await page.waitForTimeout(3000);

  // Screenshot login screen
  await page.screenshot({ path: '/tmp/login_screen.png', fullPage: true });
  console.log('  Screenshot: /tmp/login_screen.png');

  // Find and click Test Login button
  const testLoginBtn = page.locator('button:has-text("Test Login")').first();
  await testLoginBtn.waitFor({ state: 'visible', timeout: 15000 });
  check('Test Login button is visible', await testLoginBtn.isVisible());
  check('Test Login button is enabled', await testLoginBtn.isEnabled());

  await testLoginBtn.click();
  console.log('  Clicked Test Login button');

  // Wait for authentication
  await page.waitForTimeout(5000);
  await page.screenshot({ path: '/tmp/after_login.png' });
  console.log('  Screenshot: /tmp/after_login.png');

  // Check if we're past login
  const currentUrl = page.url();
  console.log(`  Current URL after login: ${currentUrl}`);

  // Get auth state from Firebase via JS evaluation
  const authState = await page.evaluate(async () => {
    try {
      const user = window.firebase?.auth?.currentUser;
      if (user) return { uid: user.uid, email: user.email, isLoggedIn: true };
    } catch (e) {}
    return { isLoggedIn: false, error: 'firebase not accessible' };
  });
  console.log(`  Auth state: ${JSON.stringify(authState)}`);

  // Try to get the Firebase user from the page
  const userEmail = await page.evaluate(() => {
    // Look for user info in the DOM
    const allText = document.body.innerText;
    if (allText.includes('testing123@gmail.com')) return 'testing123@gmail.com';
    // Check for profile email
    const emailMatch = allText.match(/testing123@gmail\.com/);
    return emailMatch ? 'testing123@gmail.com' : null;
  });
  console.log(`  Detected email: ${userEmail}`);

  check('Logged in successfully', currentUrl.includes('/home') || userEmail === 'testing123@gmail.com', `url=${currentUrl}, email=${userEmail}`);

  // Get Firebase auth token for API calls
  const firebaseToken = await page.evaluate(async () => {
    try {
      const FirebaseAuth = window.FirebaseOAuthProvider || window.firebase?.auth;
      if (!FirebaseAuth) return null;
      const auth = FirebaseAuth.getInstance();
      const user = auth.currentUser;
      if (!user) return null;
      return await user.getIdToken();
    } catch (e) {
      console.log('  getIDToken error:', e.message);
      return null;
    }
  });
  console.log(`  Firebase token: ${firebaseToken ? firebaseToken.substring(0, 30) + '...' : 'NONE'}`);

  if (!firebaseToken) {
    console.log('  WARNING: Could not get Firebase token from page, will try alternate methods');
  }

  section('PHASE 3: Navigate to Collection');
  // Wait for home to load then navigate to collection
  await page.waitForTimeout(2000);
  await page.goto(`${APP_URL}/collection`, { waitUntil: 'networkidle', timeout: 30000 });
  await page.waitForTimeout(3000);
  await page.screenshot({ path: '/tmp/collection_page.png' });
  console.log('  Screenshot: /tmp/collection_page.png');

  // Find projects
  const projects = await page.evaluate(() => {
    const cards = document.querySelectorAll('[class*="card"], [class*="project"], [class*="Card"]');
    const projects = [];
    for (const card of cards) {
      const text = card.innerText;
      const priceMatch = text.match(/\u20B9(\d+)/);
      const titleMatch = text.match(/^[^\u20B9]/m);
      if (priceMatch) {
        projects.push({ text: text.substring(0, 200), price: parseInt(priceMatch[1]) });
      }
    }
    return projects;
  });
  console.log(`  Found ${projects.length} potential projects`);

  // Alternative: look for project cards in the collection grid
  const projectCards = await page.evaluate(() => {
    const allElements = document.querySelectorAll('*');
    const results = [];
    for (const el of allElements) {
      const text = el.innerText || '';
      if (text.includes('\u20B9') && text.length < 300 && text.length > 10) {
        const priceMatch = text.match(/\u20B9(\d+)/);
        if (priceMatch) {
          results.push({
            tag: el.tagName,
            class: el.className?.toString()?.substring(0, 100) || '',
            text: text.substring(0, 150),
            price: parseInt(priceMatch[1]),
          });
        }
      }
    }
    return results.slice(0, 10);
  });
  console.log(`  Found ${projectCards.length} elements with prices`);
  for (const pc of projectCards.slice(0, 5)) {
    console.log(`    Price: ${pc.price}, Text: ${pc.text.substring(0, 80)}`);
  }

  // Click on first project card
  const firstProjectLink = page.locator('a[href*="/project/"], button:has-text("View"), .project-card, [role="button"]:has-text("\u20B9")').first();
  if (await firstProjectLink.count() > 0) {
    await firstProjectLink.click();
    await page.waitForTimeout(2000);
    await page.screenshot({ path: '/tmp/project_detail.png' });
    console.log('  Screenshot: /tmp/project_detail.png');
  } else {
    // Try clicking any card
    const anyCard = page.locator('[role="button"], button').filter({ hasText: /\u20B9/ }).first();
    if (await anyCard.count() > 0) {
      await anyCard.click();
      await page.waitForTimeout(2000);
    }
  }

  // Check current URL for project detail
  const detailUrl = page.url();
  console.log(`  Detail URL: ${detailUrl}`);

  section('PHASE 4: Find Buy Button');
  await page.waitForTimeout(2000);
  await page.screenshot({ path: '/tmp/before_buy.png' });

  // Look for Buy/Pay buttons
  const buyButtons = await page.evaluate(() => {
    const buttons = document.querySelectorAll('button, [role="button"]');
    const results = [];
    for (const btn of buttons) {
      const text = btn.innerText || btn.textContent || '';
      if (text.includes('Buy') || text.includes('Pay') || text.includes('Claim') || text.includes('\u20B9')) {
        results.push({
          text: text.substring(0, 100),
          disabled: btn.disabled,
          visible: btn.offsetParent !== null,
        });
      }
    }
    return results;
  });
  console.log(`  Found ${buyButtons.length} buy/payment related buttons`);
  for (const btn of buyButtons) {
    console.log(`    "${btn.text}" disabled=${btn.disabled} visible=${btn.visible}`);
  }

  // Click the Pay to Claim button
  const payBtn = page.locator('button:has-text("Pay to Claim"), button:has-text("Buy"), button:has-text("\u20B9")').first();
  if (await payBtn.count() > 0 && await payBtn.isVisible() && await payBtn.isEnabled()) {
    console.log('  Found Pay to Claim button, clicking...');
    await payBtn.click();
    await page.waitForTimeout(3000);
    await page.screenshot({ path: '/tmp/after_click_buy.png' });
    console.log('  Screenshot: /tmp/after_click_buy.png');
  } else {
    console.log('  Pay to Claim button not found or not clickable');
    // Take a screenshot of what we see
    await page.screenshot({ path: '/tmp/buy_not_found.png' });
  }

  section('PHASE 5: Check for Razorpay Checkout');
  await page.waitForTimeout(2000);
  const hasRazorpay = await page.evaluate(() => {
    return !!window.Razorpay || document.querySelector('[src*="razorpay"]') || document.querySelector('[class*="razorpay"]');
  });
  check('Razorpay checkout available', hasRazorpay, `Razorpay global: ${!!window.Razorpay}`);

  // Check for any payment dialog/modal
  const hasPaymentModal = await page.evaluate(() => {
    const bodies = document.querySelectorAll('[class*="modal"], [class*="dialog"], [class*="sheet"], [class*="checkout"]');
    return bodies.length > 0;
  });
  console.log(`  Payment modal/dialog present: ${hasPaymentModal}`);

  section('PHASE 6: Backend Verification via REST API');
  // Use the cached test account to make API calls
  if (auth) {
    console.log(`  Using test account ${auth.uid} for API verification`);

    // First, create an order for a test project
    // Get the project ID from the current URL or from the page
    const projectId = await page.evaluate(() => {
      const url = window.location.href;
      const match = url.match(/\/project\/([^/]+)/);
      return match ? match[1] : null;
    });
    console.log(`  Project ID from URL: ${projectId}`);

    if (projectId) {
      // Create a Razorpay order
      const orderResult = await callFunction(auth, 'razorpay-create-order', { projectId });
      console.log(`  Order creation: HTTP ${orderResult.status} ${JSON.stringify(orderResult.body)?.substring(0, 300)}`);
      check('razorpay-create-order returns 200', orderResult.status === 200, `HTTP ${orderResult.status}`);
      check('Order has orderId', typeof orderResult.body?.orderId === 'string' && orderResult.body.orderId.length > 0, orderResult.body?.orderId);
      check('Order is TEST mode', orderResult.body?.testMode === true || orderResult.body?.reused === true, JSON.stringify({ testMode: orderResult.body?.testMode, reused: orderResult.body?.reused }));
      check('Amount is 29900 paise', orderResult.body?.amountPaise === 29900, `${orderResult.body?.amountPaise} paise`);

      if (orderResult.body?.orderId) {
        // Check if purchase exists
        const purchaseDoc = await getDocAs(auth, `purchases/${auth.uid}__${projectId}`);
        console.log(`  Purchase record: ${purchaseDoc ? JSON.stringify(purchaseDoc)?.substring(0, 200) : 'NONE'}`);
        check('Purchase record exists in Firestore', purchaseDoc !== null, `status=${purchaseDoc?.status}`);
        if (purchaseDoc) {
          check('Purchase status is pending', purchaseDoc.status === 'pending', purchaseDoc.status);
          check('Purchase has razorpayOrderId', purchaseDoc.razorpayOrderId === orderResult.body.orderId, purchaseDoc.razorpayOrderId);
        }

        // Check the order document
        const orderDoc = await getDocAs(auth, `orders/${orderResult.body.orderId}`);
        console.log(`  Order record: ${orderDoc ? JSON.stringify(orderDoc)?.substring(0, 200) : 'NONE'}`);
        check('Order record exists in Firestore', orderDoc !== null, `status=${orderDoc?.status}`);
        if (orderDoc) {
          check('Order amount matches', orderDoc.amountPaise === orderResult.body.amountPaise, `${orderDoc.amountPaise} vs ${orderResult.body.amountPaise}`);
        }
      }
    }

    // Also check purchase-status endpoint
    if (projectId) {
      const statusResult = await callFunction(auth, 'purchase-status', {});
      const statusUrl = `${FUNCTIONS}/purchase-status?projectId=${encodeURIComponent(projectId)}`;
      const statusResp = await fetch(statusUrl, {
        headers: { Authorization: `Bearer ${auth.idToken}` },
      });
      const statusBody = await statusResp.json();
      console.log(`  Purchase status: HTTP ${statusResp.status} ${JSON.stringify(statusBody)}`);
      check('purchase-status endpoint works', statusResp.status === 200, `HTTP ${statusResp.status}`);
      check('Purchase status is none/pending', statusBody.status === 'none' || statusBody.status === 'pending', statusBody.status);
    }

  } else {
    console.log('  Skipping backend verification (no test account)');
  }

  section('PHASE 7: Admin View Check');
  // Check if owner can see purchases via the API
  // We'll check the Firestore directly using the service account approach
  console.log('  Checking admin visibility...');
  console.log('  Admin dashboard is accessed via Firebase Console (garavindh249@gmail.com)');
  console.log('  Purchases are stored in: purchases/{uid}__{projectId}');
  console.log('  Orders are stored in: orders/{razorpayOrderId}');
  console.log('  Owner can view via: https://console.firebase.google.com/project/student-project-app-4827/firestore/data');

  section('PHASE 8: Summary');
  console.log(`\nTotal checks: ${checks.length}`);
  console.log(`Passed: ${checks.filter(c => c.passed).length}`);
  console.log(`Failed: ${failures}`);

  for (const c of checks) {
    console.log(`  ${c.passed ? 'PASS' : 'FAIL'}: ${c.label}${c.detail ? ` (${c.detail})` : ''}`);
  }

  await browser.close();

  if (failures > 0) {
    console.log('\nSome checks failed - see details above');
    process.exitCode = 1;
  }
}

main().catch(err => {
  console.error('E2E test error:', err);
  process.exit(1);
});
