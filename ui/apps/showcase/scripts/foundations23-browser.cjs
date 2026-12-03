// Prepared browser acceptance tests. Not executed in the restricted build environment.
// Start mix phx.server, then: node scripts/foundations23-browser.cjs
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
async function eventually(check){let error;for(let i=0;i<60;i++){try{await check();return}catch(e){error=e;await new Promise(r=>setTimeout(r,100))}}throw error}
(async()=>{
 const browser=await chromium.launch({headless:true});
 try{
  for(const width of [1440,390]){
   const page=await browser.newPage({viewport:{width,height:1000},reducedMotion:'reduce'});
   await page.goto((process.env.BASE_URL||'http://127.0.0.1:4000')+'/foundations');
   await page.waitForFunction(()=>window.liveSocket?.isConnected());
   const section=page.locator('section[aria-labelledby="foundation-alert_dialog"]');
   const opener=section.getByRole('button',{name:'Review preview setting'});
   await opener.click();
   const dialog=section.getByRole('alertdialog');
   await eventually(async()=>assert(await dialog.isVisible()));
   const cancel=dialog.getByRole('button',{name:'Cancel',exact:true});
   await eventually(async()=>assert(await cancel.evaluate(el=>el===document.activeElement)));
   await page.keyboard.press('Escape');
   await eventually(async()=>assert(!(await dialog.isVisible())));
   await eventually(async()=>assert(await opener.evaluate(el=>el===document.activeElement)));
   await eventually(async()=>assert((await section.textContent()).includes('Preview setting cancelled.')));
   await opener.click();await dialog.getByRole('button',{name:'Use profile',exact:true}).click();
   await eventually(async()=>assert((await section.textContent()).includes('Preview setting confirmed.')));
   const rangeSection=page.locator('section[aria-labelledby="foundation-slider"]');
   const range=rangeSection.getByRole('slider',{name:'Concurrent tasks'});
   await range.focus();await range.press('Home');await range.press('ArrowRight');
   await eventually(async()=>assert.equal(await range.inputValue(),'2'));
   await eventually(async()=>assert.equal((await rangeSection.locator('[data-range-value]').textContent()).trim(),'2'));
   await range.press('End');await eventually(async()=>assert.equal(await range.inputValue(),'8'));
   const group=page.locator('section[aria-labelledby="foundation-input_group"]');
   await group.getByLabel('Branch name',{exact:true}).fill('feat/browser-check');
   await group.getByRole('button',{name:'Inspect',exact:true}).click();
   await eventually(async()=>assert((await group.textContent()).includes('Branch preview inspected: feat/browser-check')));
   await page.close();
  }
  console.log('PASS browser acceptance: cancel/confirm and focus return, native range keyboard input, grouped input submission at desktop/mobile with reduced motion.');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exit(1)});
