import { chromium } from 'playwright';

const APP_URL = 'http://127.0.0.1:43200';

async function main() {
  const browser = await chromium.launch({ headless: false });
  const context = await browser.newContext();
  const page = await context.newPage();

  console.log('Navigating to app...');
  await page.goto(APP_URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.waitForTimeout(3000);
  
  await page.screenshot({ path: 'initial_screen.png' });
  console.log('Screenshot saved');
  
  // List all buttons
  console.log('Listing all buttons on page...');
  const allButtons = await page.locator('button').all();
  console.log(`Total buttons found: ${allButtons.length}`);
  
  for (let i = 0; i < allButtons.length; i++) {
    const text = await allButtons[i].textContent();
    const isVisible = await allButtons[i].isVisible();
    console.log(`Button ${i+1}: text="${text}", visible=${isVisible}`);
  }
  
  // Check for any element with "Test Login" text
  console.log('\nSearching for "Test Login" anywhere...');
  const allText = await page.evaluate(() => document.body.innerText);
  console.log(`Body text length: ${allText.length}`);
  console.log(`First 500 chars: ${allText.substring(0, 500)}`);
  
  // Look for the specific pattern
  const testLoginRegex = /Test Login/i;
  const matches = allText.match(testLoginRegex);
  console.log(`Found "Test Login" pattern: ${!!matches}`);
  
  // Look for "DEBUG" label
  const debugRegex = /DEBUG/i;
  const debugMatches = allText.match(debugRegex);
  console.log(`Found "DEBUG" pattern: ${!!debugMatches}`);
  
  // Check for OutlinedButton 
  console.log('\nLooking for OutlinedButton class...');
  const outlinedElements = await page.locator('.OutlinedButton, [class*="OutlinedButton"]').all();
  console.log(`OutlinedButton-like elements: ${outlinedElements.length}`);
  
  // Look for any button with the gold/yellow color scheme
  console.log('\nLooking for buttons with gold color...');
  const goldButtons = await page.locator('button:has-text("Test")').all();
  for (const btn of goldButtons) {
    const t = await btn.textContent();
    console.log(`  Button with "Test": "${t}"`);
  }
  
  await browser.close();
}

main().catch(console.error);