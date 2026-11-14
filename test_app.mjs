import { chromium } from 'playwright';

const APP_URL = 'http://localhost:43200';

async function main() {
  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage();
  console.log('Navigating to app...');
  const response = await page.goto(APP_URL, { waitUntil: 'networkidle', timeout: 60000 });
  console.log('Response status:', response?.status());
  console.log('Final URL:', page.url());
  
  // Take screenshot
  await page.screenshot({ path: 'home_page.png', fullPage: true });
  console.log('Screenshot saved');
  
  // Check for login button
  const testLoginBtn = page.locator('button:has-text("Test Login")').first();
  const isVisible = await testLoginBtn.isVisible();
  console.log('Test Login button visible:', isVisible);
  
  await browser.close();
}

main().catch(console.error);