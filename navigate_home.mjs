import { chromium } from 'playwright';

(async () => {
  const browser = await chromium.connectOverCDP('http://127.0.0.1:42945');
  const page = browser.contexts()[0].pages()[0];
  
  // Try navigating to a known route or just clicking home if available
  // The home is usually at #/home
  await page.goto('http://localhost:43200/#/home');
  
  // Wait for the navigation to settle
  await page.waitForLoadState('networkidle');
  console.log('Current URL:', page.url());
})();
