
import { chromium } from 'playwright';

async function main() {
  const browser = await chromium.launch({ headless: false });
  const context = await browser.newContext();
  const page = await context.newPage();

  // Disable proxy for localhost
  console.log('Navigating to app without proxy...');
  
  // Actually, I cannot easily disable the proxy env here. 
  // Let's try to just visit and see if it works.
  try {
      await page.goto('http://127.0.0.1:43200/', { waitUntil: 'domcontentloaded', timeout: 60000 });
      console.log('Navigated to 127.0.0.1');
      await page.screenshot({ path: 'debug_127.png' });
  } catch (e) {
      console.error('Failed to navigate to 127.0.0.1:', e);
  }
  
  await browser.close();
}

main().catch(console.error);
