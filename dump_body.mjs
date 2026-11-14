import { chromium } from 'playwright';

async function main() {
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext();
  const page = await context.newPage();
  
  // Use a longer timeout and handle errors gracefully
  try {
      await page.goto('http://127.0.0.1:43200/', { waitUntil: 'load', timeout: 60000 });
      const content = await page.evaluate(() => document.body.innerText);
      console.log('--- Body Content ---');
      console.log(content);
      console.log('--- End Body Content ---');
      await page.screenshot({ path: 'dump.png' });
  } catch (e) {
      console.error('Error navigating:', e);
  }
  
  await browser.close();
}
main().catch(console.error);
