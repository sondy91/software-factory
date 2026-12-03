const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),postcss=require('postcss'),zlib=require('node:zlib');
(async()=>{
const root=path.resolve(__dirname,'..'),pkg=path.join(root,'packages/liveforge_ui/priv/static');
const js=fs.readFileSync(path.join(pkg,'hooks.mjs'),'utf8'),css=fs.readFileSync(path.join(pkg,'liveforge_ui.css'),'utf8');
const mod=await import('file://'+path.join(pkg,'hooks.mjs'));
for(const name of ['ThemePicker','NumberStepper','CopyAction','PetalTree','PetalComboBox','PetalResizable','PetalToast'])assert(name in mod.Hooks,name);
assert(!('ComposerReset' in mod.Hooks));assert.equal(mod.normalizeAccent('invalid'),'neutral');
assert(!js.includes('controls:invalidate'));assert(!js.includes('foundation:composer-clear'));assert(!js.includes('../vendor/'));
postcss.parse(css).walkRules(rule=>{let p=rule.parent;while(p){if(p.type==='atrule'&&(/keyframes$/.test(p.name)||p.name==='property'))return;p=p.parent}assert(rule.selector.includes('.liveforge-ui'),rule.selector)});
assert(!css.includes(':root'));assert(!css.includes('.workspace'));assert(!css.includes('.foundation-lab'));assert(!css.includes('.primitives-page'));
assert(fs.readFileSync(path.join(root,'apps/consumer_smoke/priv/static/assets/app.mjs'),'utf8').includes('/liveforge-ui/hooks.mjs'));

console.log(`PASS package assets: self-contained hooks; scoped CSS; direct consumer import. JS ${Buffer.byteLength(js)} B / ${zlib.gzipSync(js).length} B gzip; CSS ${Buffer.byteLength(css)} B / ${zlib.gzipSync(css).length} B gzip. Browser acceptance pending.`);
})().catch(e=>{console.error(e);process.exit(1)});
