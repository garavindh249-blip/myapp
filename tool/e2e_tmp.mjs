import { chromium } from 'playwright';
import fs from 'fs';
const shots='/tmp/shots'; fs.mkdirSync(shots,{recursive:true});
const browser=await chromium.launch({headless:true});
const ctx=await browser.newContext({viewport:{width:430,height:900}});
const page=await ctx.newPage();
const net=[]; page.on('response', r=>{ if(r.url().includes('razorpay')||r.url().includes('purchase-status')) net.push({url:r.url(),status:r.status()}); });
const consoleLines=[]; page.on('console', m=>consoleLines.push(m.text()));
await page.goto('http://127.0.0.1:15000');
await page.waitForTimeout(4000);
await page.screenshot({path:`${shots}/iter01_step01.png`});
// Test Login
const tl=page.getByText('Test Login');
if(await tl.count()){ await tl.click(); await page.waitForTimeout(5000); }
await page.screenshot({path:`${shots}/iter01_step02.png`});
console.log('NETWORK', JSON.stringify(net));
console.log('CONSOLE', consoleLines.filter(l=>l.includes('[BUY]')).slice(-20));
await browser.close();