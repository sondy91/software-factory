// Request lifecycle and protocol unit checks with DOM/timer stubs; not a browser test.
const assert=require('node:assert/strict'),vm=require('node:vm'),esbuild=require('esbuild');
const code=esbuild.buildSync({entryPoints:['assets/petal.js'],bundle:true,write:false,format:'iife'}).outputFiles[0].text;
let nextTimer=0;const timers=new Map(),window={addEventListener(){},removeEventListener(){}};
vm.runInNewContext(code,{window,document:{},setTimeout:(fn,ms)=>{timers.set(++nextTimer,{fn,ms});return nextTimer},clearTimeout:id=>timers.delete(id)});
const adapter=window.LiveforgePetalHooks.PetalComboBox;
function make(){
 const callbacks=[],styles={},status={hidden:true,textContent:''},empty={hidden:false},attrs={};
 const input={value:'auth',disabled:false,setAttribute:(key,value)=>attrs[key]=value};
 const hook={...adapter,searchDisposed:false,searchDisconnected:false,searchPending:null,remoteSeq:1,remoteEvent:'search',remoteTarget:null,input,loadingRow:{hidden:true},live:{textContent:''},rows:null,
  el:{dataset:{searchTimeout:'1000'},querySelector:selector=>selector.includes('status')?status:empty},
  renderRemoteResults(rows){this.rows=rows},pushEvent(event,term,cb){callbacks.push({event,term,cb})}};
 return {hook,input,callbacks,status,empty,attrs};
}
(async()=>{
 const a=make();a.hook.remoteSearch();assert.equal(a.attrs['aria-busy'],'true');assert.equal(a.callbacks[0].term,'auth');
 const first=a.callbacks[0];a.hook.remoteSeq++;a.input.value='test';a.hook.remoteSearch();first.cb({results:[{text:'Old',value:'old'}]});assert.equal(a.hook.rows,null);
 a.callbacks[1].cb({results:[{text:'Current',value:'current'},{text:'Duplicate',value:'current'},{text:'Invalid',value:'x'.repeat(121)},null]});assert.equal(a.hook.rows.length,1);assert.equal(a.hook.rows[0].value,'current');assert.equal(a.attrs['aria-busy'],'false');assert.equal(a.input.value,'test');
 a.hook.remoteSearch();a.callbacks.at(-1).cb({error:'Try another search',results:[]});assert.equal(a.status.textContent,'Try another search');assert.equal(a.empty.hidden,true);
 a.hook.remoteSearch();const timeout=a.hook.searchPending.timer;assert.equal(timers.get(timeout).ms,1000);timers.get(timeout).fn();assert.equal(a.status.textContent,'Search unavailable. Try again.');a.callbacks.at(-1).cb({results:[{text:'Too late',value:'late'}]});assert.equal(a.hook.rows.length,0);
 a.hook.remoteSearch();const pending=a.callbacks.at(-1);a.hook.disconnected();pending.cb({results:[{text:'Disconnected',value:'wrong'}]});assert.equal(a.hook.rows.length,0);const count=a.callbacks.length;a.hook.remoteSearch();assert.equal(a.callbacks.length,count);a.hook.reconnected();a.hook.remoteSearch();a.callbacks.at(-1).cb({results:[]});assert.equal(a.status.hidden,true);
 a.hook.remoteSearch();const beforeDestroy=a.callbacks.at(-1);a.hook.destroyed();beforeDestroy.cb({results:[{text:'Detached',value:'wrong'}]});assert.equal(a.hook.rows.length,0);assert.equal(a.hook.searchPending,null);
 const b=make();b.hook.remoteTarget='#target';b.hook.pushEventTo=(target,event,term,cb)=>b.callbacks.push({target,event,term,cb});b.input.value='a'.repeat(200);b.hook.remoteSearch();assert.equal(b.callbacks[0].target,'#target');assert.equal(b.callbacks[0].term.length,80);b.callbacks[0].cb({results:Array.from({length:120},(_,i)=>({text:'Worker '+i,value:'w'+i}))});assert.equal(b.hook.rows.length,50);
 b.hook.remoteSearch();const oldConfig=b.callbacks.at(-1);b.hook.remoteEvent='different';oldConfig.cb({results:[{text:'Wrong config',value:'wrong'}]});assert.equal(b.hook.rows.length,50);b.hook.cancelSearch();b.input.disabled=true;b.hook.remoteSearch();assert.equal(b.hook.searchPending,null);
 const c=make();c.hook.pushEvent=()=>Promise.reject(new Error('transport'));c.hook.remoteSearch();await Promise.resolve();await Promise.resolve();assert.equal(c.status.textContent,'Search unavailable. Try again.');assert.equal(c.attrs['aria-busy'],'false');
 assert.equal(timers.size,0);
 console.log('PASS combobox remote: stale replies, timeout/late reply, bounded/deduplicated IDs, errors/retry, target/config changes, disconnect/reconnect, disabled guard, destroy and promise rejection. DOM/timer stubs only.');
})().catch(e=>{console.error(e);process.exit(1)});
