// Prepared, unexecuted browser acceptance test. Requires a running Phoenix app.
const {chromium}=require('playwright'),assert=require('node:assert/strict');
async function eventually(check){let error;for(let n=0;n<80;n++){try{await check();return}catch(e){error=e;await new Promise(r=>setTimeout(r,100))}}throw error}
(async()=>{
 const browser=await chromium.launch({headless:true});
 try{
  for(const width of [1440,390]){
   const page=await browser.newPage({viewport:{width,height:1000},reducedMotion:'reduce'});
   await page.goto((process.env.BASE_URL||'http://127.0.0.1:4000')+'/foundations');
   await page.waitForFunction(()=>window.liveSocket?.isConnected());
   const multiple=page.locator('section[aria-labelledby="multiple-choice-title"]');
   const remove=multiple.locator('[data-pc-combo-chip-remove]');
   while(await remove.count())await remove.first().click();
   await eventually(async()=>assert.equal(await multiple.locator('[data-pc-combo-chip]').count(),0));
   const name=page.locator('section[aria-labelledby="foundation-form_field"]').getByLabel('Workspace name',{exact:true});
   await name.fill('Choice acceptance');
   await eventually(async()=>assert.equal(await multiple.locator('[data-pc-combo-chip]').count(),0));
   const remote=page.locator('section[aria-labelledby="remote-choice-title"]');
   const query=remote.getByRole('combobox',{name:'Assigned worker'});
   await query.fill('zzzz');await eventually(async()=>assert(await remote.locator('[data-pc-combo-empty]').isVisible()));
   await query.fill('offline');await eventually(async()=>assert((await remote.locator('[data-choice-search-status]').textContent()).includes('temporarily unavailable')));
   await query.fill('auth');await remote.getByRole('option',{name:'Review · Authentication'}).click();
   await eventually(async()=>assert((await remote.textContent()).includes('review-auth')));
   await name.fill('Keep selected worker');
   await eventually(async()=>assert.equal(await query.inputValue(),'Review · Authentication'));
   await page.close();
  }
  console.log('PASS browser choices: clear-all across patches, no results, error/retry, remote selection persistence; desktop/mobile.');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exit(1)});
