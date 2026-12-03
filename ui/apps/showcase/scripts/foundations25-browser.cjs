// Manual acceptance runner. NOT executed in the authoring environment.
const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs');
(async()=>{
 const browser=await chromium.launch({headless:true});
 try {
  fs.mkdirSync('evidence/foundations25',{recursive:true});
  for(const viewport of [{width:1440,height:1000},{width:390,height:844}]) {
   const page=await browser.newPage({viewport,reducedMotion:'reduce'}), errors=[];
   page.on('pageerror',error=>errors.push(error.message));
   await page.goto('http://localhost:4000/foundations/lab');
   await page.waitForFunction(()=>window.liveSocket?.isConnected());
   const workers=page.locator('#settings_workers');await workers.fill('4');await workers.press('Tab');
   await page.getByRole('button',{name:'Increase Worker limit'}).click();
   assert.equal(await workers.inputValue(),'5');
   const all=page.locator('#lab-all');assert(await all.evaluate(el=>el.indeterminate));await all.check();
   await page.waitForFunction(()=>!document.querySelector('#lab-all').indeterminate);
   await page.locator('#lab-password').fill('demo-secret');await page.getByRole('button',{name:'Show password',exact:true}).click();assert.equal(await page.locator('#lab-password').getAttribute('type'),'text');
   await page.getByRole('button',{name:'Hide password',exact:true}).click();
   await page.locator('#settings_name').fill('');await page.getByRole('button',{name:'Save preview settings'}).click();await page.locator('#lab-summary').waitFor();
   await page.locator('#settings_name').fill('Factory preview');await page.getByRole('button',{name:'Save preview settings'}).click();
   await page.locator('#lab-tags-entry').fill('review');await page.locator('#lab-tags-entry').press('Enter');await page.getByRole('button',{name:'Remove review'}).waitFor();
   await page.getByRole('button',{name:'Remove review'}).click();
   await page.locator('#lab-tree').getByText('session.ex',{exact:true}).click();
   await page.getByRole('button',{name:'Follow output',exact:true}).first().click();
   assert(await page.locator('#lab-tree [aria-selected=true]').textContent().then(x=>x.includes('session.ex')));
   await page.locator('#lab-upload-form input[type=file]').setInputFiles({name:'context.md',mimeType:'text/markdown',buffer:Buffer.from('# Upload acceptance fixture\n')});
   await page.getByRole('button',{name:'Accept uploaded files'}).click();await page.getByText('Files received and hashed; demo bytes discarded.').waitFor();
   await page.locator('#lab-message').fill('Preserve the retry behavior.');await page.getByRole('button',{name:'Send context',exact:true}).click();
   await page.waitForFunction(()=>document.querySelector('#lab-message').value==='');
   const first=page.locator('#lab-toolbar button').first();await first.focus();await page.keyboard.press('ArrowRight');assert.equal(await page.evaluate(()=>document.activeElement.textContent.trim()),'Timestamps');
   await page.locator('#lab-theme select').selectOption('crimson');await page.screenshot({path:`evidence/foundations25/lab-${viewport.width}-dark.png`,fullPage:true});
   await page.getByRole('button',{name:'Theme',exact:true}).click();await page.screenshot({path:`evidence/foundations25/lab-${viewport.width}-light.png`,fullPage:true});
   await page.evaluate(()=>window.liveSocket.disconnect());await page.evaluate(()=>window.liveSocket.connect());await page.waitForFunction(()=>window.liveSocket.isConnected());
   assert.equal(errors.length,0,errors.join('\n'));await page.close();
  }
  console.log('PASS foundation lab browser flows; review generated screenshots and screen-reader behavior separately.');
 } finally {await browser.close()}
})().catch(error=>{console.error(error);process.exit(1)});
