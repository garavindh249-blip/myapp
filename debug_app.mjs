import { chromium } from 'playwright';

const APP_URL = 'http://localhost:43200';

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
  
  // List all buttons found
  console.log('Listing all buttons on page...');
  const allButtons = await page.locator('button').all();
  console.log(`Total buttons found: ${allButtons.length}`);
  
  for (let i = 0; i < allButtons.length; i++) {
    const text = await allButtons[i].textContent();
    const isVisible = await allButtons[i].isVisible();
    console.log(`Button ${i+1}: text="${text}", visible=${isVisible}`);
  }
  
  // Also look for any text containing "Test Login"
  console.log('\nSearching for "Test Login" in page text...');
  const allText = await page.evaluate(() => document.body.innerText);
  const testLoginMatch = allText.match(/Test Login/i);
  console.log(`Found "Test Login" in body text: ${!!testLoginMatch}`);
  if (testLoginMatch) {
    console.log(`Context: "${allText.substring(testLoginMatch.index - 30, testLoginMatch.index + 30)}"`);
  }
  
  // Look for any button with "Test" in the text
  console.log('\nLooking for buttons with "Test" text...');
  const testButtons = await page.locator('button:has-text("Test")').all();
  console.log(`Buttons with "Test" text: ${testButtons.length}`);
  for (const btn of testButtons) {
    const t = await btn.textContent();
    console.log(`  - "${t}"`);
  }
  
  // Look for OutlinedButton specifically 
  console.log('\nLooking for OutlinedButton...');
  const outlinedBtns = await page.locator('OutlinedButton').all();
  console.log(`OutlinedButton count: ${outlinedBtns.length}`);
  
  await browser.close();
}

main().catch(console.error);