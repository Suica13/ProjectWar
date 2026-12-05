import { chromium } from 'file:///F:/ProjectWar/node_modules/playwright/index.mjs';
import fs from 'node:fs';
const browser=await chromium.launch({headless:true,channel:"msedge"});const page=await browser.newPage({viewport:{width:1440,height:900}});
page.on('pageerror',e=>console.log('PAGE',e.message));
await page.goto('http://127.0.0.1:8137');await page.waitForTimeout(5000);
if(await page.locator('#playerIdentity').isVisible()){await page.locator('#identityInput').fill('离线测试');await page.locator('#identityForm button').click();}
console.log((await page.locator('body').innerText()).slice(0,1000));
await page.screenshot({path:'artifacts/verification/reference-menu.png'});
for(const [name,selector] of [['formation','[data-page=formation]'],['warehouse','[data-page=warehouse]'],['settings','#shellSettings']]){
 if(name!=='settings')await page.locator('[data-section=base]').click();
 await page.locator(selector).click();await page.waitForTimeout(500);await page.screenshot({path:'artifacts/verification/reference-'+name+'.png'});
}
await browser.close();