"""Create a self-contained review artifact from compiled Phoenix-rendered pages.
Run: mix run scripts/render_catalog.exs && python scripts/build_offline_catalog.py
This is not a LiveView runtime; backend actions remain disabled.
"""
from pathlib import Path
import json, re, base64, html as html_lib
raw=json.loads(Path('/tmp/catalog-rendered.json').read_text())
pages={path:re.search(r'<body>([\s\S]*)</body>',html).group(1) for path,html in raw.items()}
# Inline our own image fixture; unavailable images show the existing initials fallback.
def inline_avatar(match):
    tag=match.group(0)
    source=re.search(r'src="([^"]+)"', tag)
    if not source or source.group(1) != '/images/avatar-geometric.svg':return ''
    encoded=base64.b64encode(Path('priv/static/images/avatar-geometric.svg').read_bytes()).decode()
    return tag.replace(source.group(1), 'data:image/svg+xml;base64,'+encoded)
for path,markup in pages.items():
    pages[path]=re.sub(r'<img\b[^>]*phx-hook="AvatarImage"[^>]*>', inline_avatar, markup)
registry=json.loads(Path('registry/components.json').read_text())['components']
# Prevent closing a script element via embedded HTML while preserving JSON values.
def embed(value):return json.dumps(value).replace('<','\\u003c')
script=r'''
const pages=JSON.parse(document.querySelector('#offline-pages').textContent);
const entries=JSON.parse(document.querySelector('#offline-registry').textContent);
let theme='dark',accent='neutral',activePath='/gallery';
const host=document.querySelector('#offline-page');
function filters(params){
 const f=document.querySelector('#catalog-filters');if(!f)return;
 for(const name of ['q','group','kind','stage'])if(params.has(name))f.elements[name].value=params.get(name);
 const query=f.elements.q.value.trim().toLowerCase().slice(0,120);
 let total=0;
 for(const entry of entries){
  const node=document.getElementById('entry-'+entry.name);if(!node)continue;
  const show=(!f.elements.group.value||entry.group===f.elements.group.value)&&(!f.elements.stage.value||entry.stage===f.elements.stage.value)&&(!f.elements.kind.value||entry.kind===f.elements.kind.value)&&[entry.title,entry.name,entry.description].join(' ').toLowerCase().includes(query);
  node.hidden=!show;node.style.display=show?'flex':'none';if(show)total++;
 }
 for(const group of document.querySelectorAll('.catalog-group'))group.hidden=![...group.querySelectorAll('.catalog-card')].some(n=>!n.hidden);
 const count=document.querySelector('#catalog-results-count');if(count)count.textContent='Showing '+total+' of '+entries.length+' entries'+(total===0?' · No matching entries. Clear the filters to recover.':'');
}
function primitiveFeedback(target){
 if(target.type==='range'&&target.closest('.foundation-slider')){
  const min=Number(target.min),max=Number(target.max);
  target.style.setProperty('--range-fill',((Number(target.value)-min)/(max-min)*100)+'%');
  const value=target.closest('.foundation-slider').querySelector('[data-range-value]');if(value)value.textContent=target.value;
 }

 const form=target.closest('.primitive-demo');if(!form)return;
 const output=form.querySelector('[data-primitive-current]');if(!output)return;
 if(target.type==='hidden')return;
 output.textContent=target.name?.endsWith('[]')?new FormData(form).getAll(target.name).filter(Boolean).join(', ')||'None':target.type==='checkbox'?String(target.checked):target.value;
}
function show(path){
 const url=new URL(path,'https://offline.invalid');activePath=url.pathname;
 const directory=activePath.startsWith('/factory/');
 const params=new URLSearchParams(url.searchParams);
 params.sort();
 const key=directory ? activePath+(params.size?'?'+params.toString():'') : activePath+(params.has('variant')?'?variant='+encodeURIComponent(params.get('variant')):'');
 host.innerHTML=pages[key]||pages[activePath]||pages['/gallery'];
 const w=document.querySelector('#workspace');w.dataset.theme=theme;w.dataset.accent=accent;
 document.querySelectorAll('[data-accent-select]').forEach(select=>select.value=accent);
 document.querySelector('#connection').textContent='Offline preview';
 const notice=document.createElement('p');notice.className='offline-notice';notice.textContent='Offline catalog preview · Phoenix-rendered snapshots. Navigation, filters, variations and themes are local preview helpers. Run the app for LiveView events. Backend action controls are disabled.';
 document.querySelector('main').prepend(notice);
 if(activePath==='/factory/pull-requests'){
  for(const button of document.querySelectorAll('button[phx-click="pull_request_file"]')){
   const fileParams=new URLSearchParams(params);
   fileParams.set('file',button.getAttribute('phx-value-file-id'));
   fileParams.sort();
   const filePath=activePath+'?'+fileParams.toString();
   if(!pages[filePath])continue;
   const link=document.createElement('a');link.href=filePath;link.className=button.className;
   if(button.getAttribute('aria-pressed')==='true')link.setAttribute('aria-current','true');
   link.append(...button.childNodes);button.replaceWith(link);
  }
 }
 document.querySelectorAll('button[popovertarget],button[phx-click],button[data-decision],button[data-copy-code],button[data-copy-message],.composer button,.pc-chat__composer button,.control-instruction button,.settings-card button,.monitor-panel button,.delivery-filters button,.prompt-demo button,.pc-data-table button,.clarification-card button,.pc-command-trigger,.pc-chat__scroll-btn,[data-pc-alert-dialog-close],#session-search button,.output-filters button,.directory-filters button,#workspace-settings-form button,.task-intake-form button,.worker-form button,.primitive-demo button,.foundation-lab button,.foundation-stepper button,[data-password-reveal],[data-copy-action],.foundation-composer button,.interactive-menu button,.choice-tabs__tab,.interactive-tooltip button').forEach(b=>{b.disabled=true;b.title='Run the Phoenix application to use this server action'});
 document.querySelectorAll('.foundation-lab input,.foundation-lab textarea,.foundation-lab select,.foundation-stepper input,.foundation-tags input,.foundation-composer textarea,.overlay-panel input,#session-search input,#session-search select,.output-filters input,.output-filters select,.foundation-field select,.settings-card input,.settings-card select,.delivery-filters input,.delivery-filters select,.prompt-demo textarea,.prompt-demo input,.prompt-demo select,.pc-data-table input,.pc-data-table select,.clarification-card input,.clarification-card textarea,.pc-command__input,.pc-combo-box__input,.directory-filters input,.directory-filters select,#workspace-settings-form input,#workspace-settings-form select,.task-intake-form input,.task-intake-form textarea,.task-intake-form select,.worker-form input,.worker-form select').forEach(el=>el.disabled=true);
 document.querySelectorAll('.pc-resizable__handle,.pc-context-menu__trigger').forEach(el=>{el.tabIndex=-1;el.setAttribute("aria-disabled","true")});
 filters(url.searchParams);
}
document.addEventListener('click',e=>{
 const themeButton=e.target.closest('[data-theme-toggle]');if(themeButton){theme=theme==='dark'?'light':'dark';document.querySelector('#workspace').dataset.theme=theme;return}
 const a=e.target.closest('a');if(!a)return;const href=a.getAttribute('href');if(!href||href.startsWith('#'))return;
 if(href.startsWith('/gallery/pagination?')&&href.includes('page=')){e.preventDefault();document.querySelector('.offline-notice').textContent='Pagination events and page navigation require the running Phoenix application. Use the variation picker for static page examples.';return}
 if(href.includes('/output?')){e.preventDefault();document.querySelector('.offline-notice').textContent='NDJSON export requires the running Phoenix application. This offline artifact has no backend connection.';return}
 if(href.startsWith('/storybook')){e.preventDefault();document.querySelector('.offline-notice').textContent='PhoenixStorybook runs in the actual app at http://localhost:4000/storybook. This offline artifact contains catalog snapshots only.';return}
 if(href==='/'||href==='/factory'||href.startsWith('/factory/')||href==='/workbench'||href==='/login'||href==='/foundations'||href.startsWith('/gallery')||href.startsWith('/sessions')){e.preventDefault();show(href);document.querySelector('#catalog-detail')?.scrollIntoView({block:'start'});}
});
document.addEventListener('change',e=>{
 primitiveFeedback(e.target);
 if(e.target.matches('[data-accent-select]')){accent=e.target.value;document.querySelector('#workspace').dataset.accent=accent;document.querySelectorAll('[data-accent-select]').forEach(select=>select.value=accent);return}
 if(e.target.id==='specimen-variant'){show(activePath+'?variant='+encodeURIComponent(e.target.value));return}
 if(e.target.closest('#catalog-filters'))filters(new URLSearchParams());
});
document.addEventListener('input',e=>{primitiveFeedback(e.target);if(e.target.id==='catalog-search')filters(new URLSearchParams())});
document.addEventListener('submit',e=>{e.preventDefault();if(e.target.id==='catalog-filters')filters(new URLSearchParams())});
show('/foundations');
'''
css=Path('priv/static/assets/app.css').read_text()
html='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Liveforge component catalog · Offline preview</title><style>'+css+'''.offline-notice{padding:14px;border:1px solid var(--line);border-radius:8px;color:var(--amber);margin:0 0 25px;font-size:12px}[hidden]{display:none!important}</style></head><body><div id="offline-page"></div><script type="application/json" id="offline-pages">'''+embed(pages)+'</script><script type="application/json" id="offline-registry">'+embed(registry)+'</script><script>'+script+'</script></body></html>'
notices = html_lib.escape('\n\n'.join(Path(path).read_text() for path in ['third_party/lucide/LICENSE', 'third_party/heroicons/LICENSE', '../../vendor/petal_components/LICENSE.md', 'third_party/comrak/COPYING', 'priv/static/assets/licenses/Tailwind-LICENSE.txt']))
html = html.replace('<body>', '<body><template id="third-party-notices"><pre>' + notices + '</pre></template>', 1)
Path('appearance-preview.html').write_text(html)
Path('/tmp/offline-catalog-check.js').write_text(script)
print(f'Wrote offline catalog with {len(pages)} real rendered pages/variations ({len(html):,} characters).')
