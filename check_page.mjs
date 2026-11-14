import { chromium } from 'playwright';

(async () => {
  const browser = await chromium.connectOverCDP('http://127.0.0.1:42945');
  const page = browser.contexts()[0].pages()[0];
  console.log('URL:', page.url());
  const content = await page.content();
  console.log('Contains Test Login:', content.includes('Test Login'));
})();
