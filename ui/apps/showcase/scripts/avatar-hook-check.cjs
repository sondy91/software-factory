// Lifecycle checks with an image stub, not a browser image/network test.
const assert=require('node:assert/strict');
const fs=require('node:fs');
(async()=>{
 const {AvatarImage}=await import('data:text/javascript;base64,'+Buffer.from(fs.readFileSync('../../packages/liveforge_ui/assets/js/avatar_hook.js','utf8')).toString('base64'));
 const handlers=new Map();
 const image={src:'/images/first.svg',complete:false,naturalWidth:0,hidden:false,getAttribute(){return this.src},addEventListener(name,fn){handlers.set(name,fn)},removeEventListener(name,fn){assert.equal(handlers.get(name),fn);handlers.delete(name)}};
 const hook={...AvatarImage,el:image};hook.mounted();assert.equal(image.hidden,true);
 image.complete=true;image.naturalWidth=96;handlers.get('load')();assert.equal(image.hidden,false);
 image.naturalWidth=0;handlers.get('error')();assert.equal(image.hidden,true);hook.updated();assert.equal(image.hidden,true);
 image.src='/images/second.svg';image.complete=false;hook.updated();assert.equal(image.hidden,true);assert.equal(hook.source,'/images/second.svg');
 image.complete=true;image.naturalWidth=96;hook.updated();assert.equal(image.hidden,false);
 hook.destroyed();assert.equal(handlers.size,0);
 console.log('PASS: avatar loading/error fallback, cached success, source replacement, patch reconciliation and listener cleanup. DOM stub; browser verification pending.');
})().catch(error=>{console.error(error);process.exit(1)});
