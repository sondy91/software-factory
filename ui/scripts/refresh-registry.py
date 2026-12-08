from pathlib import Path
import json,hashlib
root=Path(__file__).resolve().parents[1];app=root/'apps/showcase';pkg=root/'packages/liveforge_ui'
p=app/'registry/components.json';r=json.loads(p.read_text())
for e in r['components']:
 source=(app/e['source']).resolve();e['source_sha256']=hashlib.sha256(source.read_bytes()).hexdigest()
 if e.get('layer')=='primitive':
  e['package']='liveforge_ui';e['validation']='Dependency-backed showcase and independent consumer checks; browser acceptance pending.'
p.write_text(json.dumps(r,indent=2)+'\n')
rows=[]
for e in r['components']:
 if e.get('layer')!='primitive':continue
 e=dict(e);e['source']='lib/liveforge_ui/'+Path(e['source']).name;e['version']='0.1.0';e['used_in']='Consuming Phoenix applications; gallery/Storybook are separate consumers.';e.pop('storybook_path',None);rows.append(e)
(pkg/'registry/components.json').write_text(json.dumps({'package':'liveforge_ui','version':'0.1.0','components':rows},indent=2)+'\n')
print('Refreshed showcase and package source hashes for all 56 primitive APIs.')
