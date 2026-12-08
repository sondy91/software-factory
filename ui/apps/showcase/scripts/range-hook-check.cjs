// Hook lifecycle unit tests using DOM stubs; browser keyboard/focus tests remain pending.
const fs=require('node:fs'),assert=require('node:assert/strict');
(async()=>{
 const {RangeInput}=await import('data:text/javascript;base64,'+Buffer.from(fs.readFileSync('../../packages/liveforge_ui/assets/js/range_hook.js','utf8')).toString('base64'));
 const handlers=new Map(),styles=new Map(),output={textContent:''};
 let input={min:'1',max:'8',value:'4',style:{setProperty:(key,value)=>styles.set(key,value)}};
 const el={addEventListener:(name,fn)=>handlers.set(name,fn),removeEventListener:(name,fn)=>{assert.equal(handlers.get(name),fn);handlers.delete(name)},querySelector:selector=>selector.startsWith('input')?input:output};
 const hook={...RangeInput,el};hook.mounted();assert.equal(output.textContent,'4');assert(Math.abs(parseFloat(styles.get('--range-fill'))-42.857)<.01);
 input.value='8';handlers.get('input')({target:input});assert.equal(styles.get('--range-fill'),'100%');assert.equal(output.textContent,'8');
 input.value='1';hook.updated();assert.equal(styles.get('--range-fill'),'0%');
 input={min:'0',max:'100',value:'25',style:{setProperty:(key,value)=>styles.set(key,value)}};hook.updated();assert.equal(styles.get('--range-fill'),'25%');assert.equal(input.value,'25');
 input.value='80';handlers.get('input')({target:{}});assert.equal(styles.get('--range-fill'),'25%');
 input.max='0';hook.sync();assert.equal(styles.get('--range-fill'),'25%');
 hook.destroyed();assert.equal(handlers.size,0);
 console.log('PASS range hook: immediate local fill/label, patch/node replacement, nested-event guard, invalid bounds and listener cleanup. Does not mutate submitted values; DOM stubs only.');
})().catch(e=>{console.error(e);process.exit(1)});
