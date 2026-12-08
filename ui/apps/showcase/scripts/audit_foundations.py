"""Audit the local registry/APIs/specimens, not vendor completeness or browser behavior."""
import hashlib,json,re
from pathlib import Path
registry=json.loads(Path('registry/components.json').read_text())
entries=registry['components']
primitives=[entry for entry in entries if entry['layer']=='primitive']
assert len(primitives)==56
assert len({entry['name'] for entry in entries})==len(entries)
rows=[]
for entry in primitives:
    source=Path(entry['source']);text=source.read_text()
    assert 'defmodule '+entry['module']+' do' in text,entry['name']
    assert re.search(r'\bdef\s+'+re.escape(entry['function'])+r'\(',text),entry['name']
    story=Path(entry['storybook_path'].removeprefix('/')+'.story.exs')
    assert story.is_file(),str(story)
    assert 'PrimitiveExamples.specimen' in story.read_text(),str(story)
    rows.append({key:entry[key] for key in ['name','module','function','source','storybook_path','variants']})
    rows[-1]['browser_verified']=False
outside=[entry['name'] for entry in entries if entry['name'] in ['brand_logo','loading_indicator','theme_picker']]
report={'version':'0.26.0','scope':'Local source, public API declarations, registry and specimen wiring; browser acceptance is not verified.','counts':{'primitives':len(primitives),'catalog_entries':len(entries),'components':sum(e['kind']=='component' for e in entries),'compositions':sum(e['kind']=='composition' for e in entries)},'capability_extensions':{'combobox_multiple':'prototype','combobox_remote':'prototype','numeric_stepper':'prototype','mixed_checkbox':'prototype','menu_choices':'prototype'},'already_available_outside_curated_primitive_count':outside,'primitives':rows,'release_gates_pending':['browser keyboard/focus','screen readers','responsive visual acceptance','reconnect under real LiveView patches']}
Path('registry/foundation-audit.json').write_text(json.dumps(report,indent=2)+'\n')
lines=['# Foundation coverage audit (v0.26)','',report['scope'],'',f"{len(primitives)} curated primitive entries; {len(entries)} total catalog entries. Choice extensions do not add primitive counts.",'','| Primitive | Public API | Specimen variants |','| --- | --- | --- |']
for entry in rows:lines.append(f"| {entry['name']} | {entry['module']}.{entry['function']}/1 | {', '.join(entry['variants'])} |")
lines+=['','Already available outside this curated count: '+', '.join(outside)+'. These are not missing implementation tasks. Other larger component patterns and compositions remain separate.','','The audit checks callable declarations and source/specimen relationships. ExUnit additionally checks exported functions and exercises server rendering/events. DOM-stub hook tests and HTTP checks have their own evidence. None proves rendered browser focus, keyboard or screen-reader behavior.','','Remaining: production adapters, nested submenus and optional advanced widgets; browser/reconnect/visual/accessibility acceptance. See FOUNDATION-COMPLETION.md. Existing source from a dependency is not counted as implemented API coverage.']
Path('docs/FOUNDATION-AUDIT.md').write_text('\n'.join(lines)+'\n')
print(f'PASS local foundation audit: {len(rows)} APIs and Storybook specimen files; {len(entries)} registry entries; browser gates remain open.')
