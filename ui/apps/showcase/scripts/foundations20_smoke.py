"""Read-only HTTP checks; these do not execute browser interactions."""
import json, urllib.request
from pathlib import Path
base='http://127.0.0.1:4000'
registry=json.loads(Path('registry/components.json').read_text())['components']
names=json.loads(Path('registry/foundations.json').read_text())['second_batch']
count=0
for entry in registry:
    if entry['name'] not in names:continue
    for suffix in ['']+['?variant='+v for v in entry['variants']]:
        path='/gallery/'+entry['name']+suffix
        with urllib.request.urlopen(base+path) as r:
            body=r.read().decode();assert r.status==200
            assert entry['title'] in body,path
            assert 'primitive-'+entry['name'] in body,path
        count+=1
    path=entry['storybook_path']
    with urllib.request.urlopen(base+path) as r:
        assert r.status==200,path
        assert 'primitive-'+entry['name'] in r.read().decode(),path
    count+=1
with urllib.request.urlopen(base+'/foundations') as r:
    body=r.read().decode()
    assert len(names)==7
    for name in names:assert 'foundation-'+name in body
count+=1
print(f'PASS: {count} HTTP rendering checks across seven primitive entries, variants, Storybook and /foundations. Browser behavior unverified.')
