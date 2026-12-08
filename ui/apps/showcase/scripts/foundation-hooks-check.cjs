// Hook lifecycle unit checks with DOM stubs. These do not replace browser tests.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const esbuild=require('esbuild');
const bundle=esbuild.buildSync({entryPoints:['assets/petal.js'],bundle:true,write:false,format:'iife',target:'es2020'}).outputFiles[0].text;
const window={addEventListener(){},removeEventListener(){}};
const document={addEventListener(){},removeEventListener(){},activeElement:null};
vm.runInNewContext(bundle,{window,document,console,setTimeout,clearTimeout,requestAnimationFrame:fn=>fn()});
const {ChoiceTabs,DropdownMenu,Tooltip,PetalComboBox}=window.LiveforgePetalHooks;
function emitter(extra={}){
 const listeners=new Map();
 return {...extra,listeners,addEventListener(name,fn){const list=listeners.get(name)||[];list.push(fn);listeners.set(name,list)},removeEventListener(name,fn){listeners.set(name,(listeners.get(name)||[]).filter(x=>x!==fn))},emit(name,event){for(const fn of listeners.get(name)||[])fn(event)}};
}
function attributes(extra={}) {return {...extra,attrs:{},setAttribute(k,v){this.attrs[k]=v},getAttribute(k){return this.attrs[k]},removeAttribute(k){delete this.attrs[k]}}}
const el=emitter({dataset:{selected:'one',onChange:'changed'}});
const panels={};
const tabs=['one','disabled','two'].map(value=>{const tab=attributes({dataset:{tabValue:value},disabled:value==='disabled',focus(){this.focused=true},closest(selector){return selector==='.choice-tabs'?el:this}});tab.attrs['aria-controls']=value+'-panel';panels[value+'-panel']={hidden:value!=='one'};return tab});
const nested=attributes({disabled:false,closest(selector){return selector==='[role="tab"]'?this:{}}});
el.querySelectorAll=()=>[...tabs,nested];
document.getElementById=id=>panels[id];
const pushed=[];
const hook={...ChoiceTabs,el,pushEvent:(event,data)=>pushed.push({event,data})};hook.mounted();
let prevented=false;
el.emit('keydown',{target:tabs[0],key:'ArrowRight',preventDefault(){prevented=true}});
assert(prevented);assert.equal(hook.current,'two');assert(tabs[2].focused);assert.equal(panels['two-panel'].hidden,false);assert.equal(pushed.length,1);
el.emit('click',{target:tabs[1]});assert.equal(hook.current,'two');
el.emit('click',{target:nested});assert.equal(hook.current,'two');
// A patch with the same seed must reassert the local selected panel.
tabs[2].attrs['aria-selected']='false';panels['two-panel'].hidden=true;hook.updated();assert.equal(tabs[2].attrs['aria-selected'],'true');assert.equal(panels['two-panel'].hidden,false);
el.dataset.selected='two';hook.updated();el.dataset.selected='one';hook.updated();assert.equal(hook.current,'one');
el.emit('keydown',{target:tabs[0],key:'End',preventDefault(){}});assert.equal(hook.current,'two');
el.emit('keydown',{target:tabs[2],key:'Home',preventDefault(){}});assert.equal(hook.current,'one');
tabs.forEach(t=>t.disabled=true);hook.updated();assert.equal(hook.current,undefined);assert(Object.values(panels).every(p=>p.hidden));
hook.destroyed();assert.equal(el.listeners.get('click').length,0);assert.equal(el.listeners.get('keydown').length,0);
// Native/server validation links are merged and restored on each validation path.
const input=attributes();const requiredError={id:'profile-error',hidden:true,textContent:''};
const comboEl={dataset:{describedBy:'external help server-error',invalid:'true'},querySelector(selector){return selector.includes('__input')?input:requiredError}};
const combo={...PetalComboBox,el:comboEl,input,errorEl:requiredError};combo.syncValidation();assert.equal(input.attrs['aria-describedby'],'external help server-error');assert.equal(input.attrs['aria-invalid'],'true');
combo.showError('Select an option');assert.equal(input.attrs['aria-describedby'],'external help server-error profile-error');assert.equal(input.attrs['aria-invalid'],'true');
combo.clearError();assert.equal(input.attrs['aria-describedby'],'external help server-error');assert.equal(input.attrs['aria-invalid'],'true');
comboEl.dataset.invalid='';combo.syncValidation();assert.equal(input.attrs['aria-invalid'],undefined);
// Actual Petal menu lifecycle with only panel layout stubbed.
const trigger=attributes({disabled:false,contains(target){return target===this},getBoundingClientRect(){return {left:12,bottom:34}}});
const menuEl=emitter({dataset:{pcContextMenuPanel:'menu'},contains(){return true},querySelector(selector){return selector.includes('__trigger')?trigger:null}});
const menu={...DropdownMenu,el:menuEl,openAt(x,y,{focusFirst}){this.open=true;this.point=[x,y];this.first=focusFirst},items(){return [{focus(){menu.lastFocused=true}}]},close(){this.open=false},showPanel(){},position(){}};menu.mounted();
menuEl.emit('click',{target:trigger});assert.equal(menu.open,true);assert.deepEqual(menu.point,[12,34]);
trigger.attrs['aria-expanded']='false';menu.updated();assert.equal(trigger.attrs['aria-expanded'],'true');
menuEl.emit('keydown',{target:trigger,key:'ArrowUp',preventDefault(){}});assert(menu.lastFocused);
trigger.disabled=true;menu.updated();assert.equal(menu.open,false);assert.equal(trigger.attrs['aria-expanded'],'false');
menuEl.emit('click',{target:trigger});assert.equal(menu.open,false);assert.equal(menu.inTrigger(trigger),false);
menu.destroyed();assert.equal(menuEl.listeners.get('click').length,0);
let tooltipEscape;document.addEventListener=(name,fn)=>{if(name==='keydown')tooltipEscape=fn};document.removeEventListener=(name,fn)=>{if(name==='keydown'&&fn===tooltipEscape)tooltipEscape=null};
const classes=new Set();const tipEl=emitter({matches:selector=>selector!==':hover',classList:{add:c=>classes.add(c),remove:c=>classes.delete(c)},contains:target=>target===input});
const tip={...Tooltip,el:tipEl};tip.mounted();tooltipEscape({key:'Escape'});assert(classes.has('interactive-tooltip--dismissed'));
document.activeElement=input;tipEl.emit('pointerleave',{});assert(classes.has('interactive-tooltip--dismissed'));tipEl.emit('focusout',{relatedTarget:null});assert.equal(classes.size,0);tip.destroyed();assert.equal(tooltipEscape,null);
console.log('PASS: tabs keyboard/nesting/disabled/patch/cleanup; combobox native + server validation; dropdown activation/patch/disabled/cleanup; tooltip Escape/cleanup. DOM stubs only; browser verification pending.');
