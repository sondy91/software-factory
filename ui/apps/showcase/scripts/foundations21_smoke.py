"""Read-only HTTP checks; these do not execute browser interactions."""
import json, urllib.request
from pathlib import Path
base='http://127.0.0.1:4000'
registry=json.loads(Path('registry/components.json').read_text())['components']
names=json.loads(Path('registry/foundations.json').read_text())['third_batch']
count=0
for entry in registry:
    if entry['name'] not in names:continue
    for suffix in ['']+['?variant='+v for v in entry['variants']]:
        path='/gallery/'+entry['name']+suffix
        with urllib.request.urlopen(base+path) as r:
            body=r.read().decode();assert r.status==200
            assert entry['title'] in body,path
            assert ('foundation-empty' if entry['name']=='empty_state' else 'foundation-'+entry['name'].replace('_','-')) in body,path
        count+=1
    path=entry['storybook_path']
    with urllib.request.urlopen(base+path) as r:
        assert r.status==200,path
        assert ('foundation-empty' if entry['name']=='empty_state' else 'foundation-'+entry['name'].replace('_','-')) in r.read().decode(),path
    count+=1
with urllib.request.urlopen(base+'/foundations') as r:
    body=r.read().decode()
    assert len(names)==7
    for name in names:assert 'foundation-'+name in body
count+=1
print(f'PASS: {count} HTTP rendering checks across seven primitive entries, variants, Storybook and /foundations. Browser behavior unverified.')

with urllib.request.urlopen(base+'/gallery/pagination?variant=large&page=5000') as r:
    assert 'Page 5000 of 10000' in r.read().decode()
with urllib.request.urlopen(base+'/images/avatar-geometric.svg') as r:
    assert r.status==200 and 'image/svg+xml' in r.headers['Content-Type']
try:
    urllib.request.urlopen(base+'/images/missing-avatar.svg')
    raise AssertionError('Missing image unexpectedly exists')
except urllib.error.HTTPError as error:
    assert error.code==404
print('PASS: native page-query navigation, original SVG fixture and missing-image 404 (3 additional HTTP checks).')
