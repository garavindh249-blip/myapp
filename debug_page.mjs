import { chromium } from 'playwright';

async function main() {
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext();
  const page = await context.newPage();
  
  // Navigate with networkidle and wait longer
  console.log('Navigating to app...');
  const response = await page.goto('http://127.0.0.1:43200/', { 
      waitUntil: 'networkidle', 
      timeout: 120000 
  });
  console.log('Response status:', response?.status());
  
  // Wait additional time for Flutter to render
  await page.waitForTimeout(5000);
  
  // Get body content
  const content = await page.evaluate(() => document.body.innerHTML);
  console.log('Body HTML length:', content?.length);
  
  // Also get all elements
  const allText = await page.evaluate(() => document.body.innerText);
  console.log('Body text length:', allText?.length);
  
  if (allText && allText.length > 0) {
      console.log('First 300 chars:', allText.substring(0, 300));
  }
  
  // Look for Test Login
  const testLoginRegex = /Test Login/i;
  const matches = allText?.match(testLoginRegex);
  console.log('Found "Test Login":', !!matches);
  
  await page.screenshot({ path: 'full_dump.png' });
  
  await browser.close();
}
main().catch(console.error);
