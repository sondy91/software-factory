const fs=require('node:fs'),path=require('node:path'),cp=require('node:child_process'),postcss=require('postcss');
const root=path.resolve(__dirname,'..'),pkg=path.join(root,'packages/liveforge_ui');
const bin=name=>path.join(root,'node_modules/.bin',name);
const upstream=path.join(root,'vendor/petal_components/assets/js/petal_components.js');
cp.execFileSync(bin('esbuild'),[path.join(pkg,'assets/js/index.js'),'--bundle','--minify','--format=esm','--target=es2020','--alias:@petal='+upstream,'--outfile='+path.join(pkg,'priv/static/hooks.mjs')],{stdio:'inherit'});
// Upstream implementation snapshots are build inputs only. The shipped bundle is self-contained.
const files=['base.css','petal-upstream.css','petal.css','icons.css','themes.css','brand.css','inputs.css','cards.css','choices.css','interactive.css','disclosures.css','display.css','structure.css','controls.css','foundation-extensions.css'];
const css='@layer theme,base,liveforge,components,utilities,overrides;\n@import "tailwindcss" source(none);\n'+files.map(file=>'@import "./'+file+'"'+(file==='petal-upstream.css'?'':' layer(overrides)')+';').join('\n')+'\n@custom-variant dark (&:where(.dark, .dark *, [data-theme="dark"], [data-theme="dark"] *));\n@source "../../lib";\n@source inline("hidden sr-only overflow-hidden animate-spin opacity-25 opacity-75");\n';
const input=path.join(pkg,'assets/css/entry.generated.css'),temp=path.join(pkg,'assets/css/compiled.generated.css');fs.writeFileSync(input,css);
cp.execFileSync(bin('tailwindcss'),['-i',input,'-o',temp,'--minify'],{cwd:root,stdio:'inherit'});
const tree=postcss.parse(fs.readFileSync(temp,'utf8'));
function split(s){let depth=0,quote='',escape=false,start=0,out=[];for(let i=0;i<s.length;i++){let c=s[i];if(escape){escape=false;continue}if(c==='\\'){escape=true;continue}if(quote){if(c===quote)quote='';continue}if(c==='"'||c==="'"){quote=c;continue}if(c==='('||c==='[')depth++;if(c===')'||c===']')depth--;if(c===','&&depth===0){out.push(s.slice(start,i));start=i+1}}out.push(s.slice(start));return out}
tree.walkRules(rule=>{
 let p=rule.parent;while(p){if(p.type==='atrule'&&(/keyframes$/.test(p.name)||p.name==='property'))return;p=p.parent}
 rule.selector=split(rule.selector).map(selector=>{
  let s=selector.trim().replaceAll('.workspace','.liveforge-ui').replaceAll('.liveforge-story','.liveforge-ui').replaceAll(':root','.liveforge-ui').replaceAll(':host','.liveforge-ui');
  // Showcase/lab layout selectors do not ship as public styling.
  return s.includes('.liveforge-ui')?s:':where(.liveforge-ui) '+s;
 }).join(',');
});
fs.writeFileSync(path.join(pkg,'priv/static/liveforge_ui.css'),'/* LiveforgeUI 0.1.0; scoped generated styles. See LICENSE and NOTICE. */\n'+tree.toString());
fs.unlinkSync(input);fs.unlinkSync(temp);
console.log('Built self-contained hooks.mjs and scoped liveforge_ui.css.');
