
import { chromium } from 'playwright';

async function main() {
  const browser = await chromium.launch({ headless: false });
  const context = await browser.newContext();
  const page = await context.newPage();

  console.log('Navigating to app...');
  await page.goto('http://127.0.0.1:43200/', { waitUntil: 'load', timeout: 60000 });
  
  // Wait for the login screen
  console.log('Waiting for login screen...');
  
  // Try to find the button by text content
  const testLoginBtn = page.locator('text=Test Login').first();
  const isVisible = await testLoginBtn.isVisible();
  console.log(`Is Test Login button visible? ${isVisible}`);
  
  if (!isVisible) {
      const allText = await page.evaluate(() => document.body.innerText);
      console.log('--- All Page Text ---');
      console.log(allText);
      console.log('--- End Page Text ---');
  }

  await page.screenshot({ path: 'debug_button_v2.png' });
  await browser.close();
}

main().catch(console.error);
