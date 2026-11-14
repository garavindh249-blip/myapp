import { chromium } from 'playwright';

const APP_URL = 'http://localhost:43200';
const USER_EMAIL = 'testing123@gmail.com';
const USER_PASS = 'Ash@3126';

async function main() {
  console.log(`Launching browser for ${APP_URL}`);
  const browser = await chromium.launch({ headless: false });
  const context = await browser.newContext();
  const page = await context.newPage();

  console.log('Navigating to app...');
  await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.waitForTimeout(3000);
  
  // Take screenshot
  await page.screenshot({ path: 'initial_screen.png' });
  console.log('Screenshot saved: initial_screen.png');
  
  // Strategy 1: Find by text "Test Login" in any button
  console.log('Looking for Test Login button...');
  let testLoginBtn;
  
  // Try multiple approaches
  const possibleSelectors = [
    'button:has-text("Test Login")',
    'button:has-text("Test")',
    '[role="button"]:has-text("Test Login")',
    'text=Test Login',
  ];
  
  for (const selector of possibleSelectors) {
    const btn = page.locator(selector).first();
    const isVisible = await btn.isVisible();
    if (isVisible) {
      testLoginBtn = btn;
      console.log(`Found Test Login button with selector: ${selector}`);
      break;
    }
  }
  
  if (!testLoginBtn) {
    console.log('Test Login button not found with any selector, taking additional screenshot');
    await page.screenshot({ path: 'no_test_login_found.png' });
    // List all buttons found
    const allButtons = await page.locator('button').all();
    for (const btn of allButtons) {
      const text = await btn.textContent();
      console.log('Button text:', text);
    }
    await browser.close();
    return;
  }
  
  console.log('Clicking Test Login...');
  await testLoginBtn.click();

  // Wait for authentication - wait for URL change or email to appear
  console.log('Waiting for authentication...');
  await page.waitForTimeout(8000);
  
  const currentUrl = page.url();
  console.log(`Current URL after login: ${currentUrl}`);
  
  await page.screenshot({ path: 'after_login.png' });
  console.log('Screenshot saved: after_login.png');
  
  // Check if email is visible in the page text
  const allText = await page.evaluate(() => document.body.innerText);
  if (allText.includes('testing123@gmail.com')) {
    console.log('SUCCESS: User email testing123@gmail.com found in page!');
  } else {
    console.log('Email not found in page text, checking URL...');
  }
  
  await browser.close();
}

main().catch(console.error);