const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const pending=[],timers=new Map();let nextTimer=0,listener,writes=[];
const context={window:{LiveforgeClipboardHooks:{}},navigator:{clipboard:{writeText(text){writes.push(text);return new Promise((resolve,reject)=>pending.push({resolve,reject}))}}},setTimeout(fn){timers.set(++nextTimer,fn);return nextTimer},clearTimeout(id){timers.delete(id)}};
vm.runInNewContext(fs.readFileSync('assets/hooks.js','utf8'),context);
const source={value:'partial()'},feedback={textContent:''},button={textContent:'Copy code'};
const el={isConnected:true,contains(b){return b===button},querySelector(s){return s.includes('source')?source:feedback},querySelectorAll(){return [button]},addEventListener(_,fn){listener=fn},removeEventListener(_,fn){assert.equal(fn,listener);listener=null}};
const hook={...context.window.LiveforgeHooks.CodeBlock,el};const click=()=>listener({target:{closest:()=>button}});
(async()=>{
 hook.mounted();let p=click();assert.equal(writes.at(-1),'partial()');source.value='complete()';hook.updated();pending.shift().resolve();await p;assert.equal(feedback.textContent,'');assert.equal(button.textContent,'Copy code');
 p=click();pending.shift().resolve();await p;assert.equal(writes.at(-1),'complete()');assert.equal(button.textContent,'Copied');assert.equal(timers.size,1);
 let old=click(),fresh=click();pending.shift().resolve();await old;pending.shift().reject(new Error('denied'));await fresh;assert.equal(button.textContent,'Copy unavailable');assert.match(feedback.textContent,/manually/);
 context.navigator.clipboard=null;await click();assert.match(feedback.textContent,/manually/);
 context.navigator.clipboard={writeText(){return new Promise((resolve,reject)=>pending.push({resolve,reject}))}};
 p=click();hook.destroyed();pending.shift().resolve();await p;assert.equal(listener,null);assert.equal(timers.size,0);
 console.log('Code-copy streaming patch lifecycle stub checks passed.');
})().catch(e=>{console.error(e);process.exitCode=1});
