import { chromium } from 'playwright';

(async () => {
  const browser = await chromium.connectOverCDP('http://127.0.0.1:42945');
  const defaultContext = browser.contexts()[0];
  const page = defaultContext.pages()[0];
  
  // Wait for login button
  const loginButton = await page.getByRole('button', { name: /Test Login/i });
  await loginButton.click();
  
  // Wait for navigation
  await page.waitForLoadState('networkidle');
  console.log('Current URL:', page.url());
})();
