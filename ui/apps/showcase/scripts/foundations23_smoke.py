"""Read-only HTTP rendering checks, not browser interaction tests."""
import json,urllib.request
from pathlib import Path
base='http://127.0.0.1:4000'
entries=json.loads(Path('registry/components.json').read_text())['components']
names=json.loads(Path('registry/foundations.json').read_text())['fifth_batch']
markers={'alert_dialog':'foundation-alert-dialog','button_group':'foundation-button-group','input_group':'foundation-input-group','slider':'foundation-slider'}
count=0
for entry in entries:
    name=entry['name']
    if name not in names:continue
    for suffix in ['']+['?variant='+variant for variant in entry['variants']]:
        path='/gallery/'+name+suffix
        with urllib.request.urlopen(base+path) as response:
            assert response.status==200
            assert markers[name] in response.read().decode(),path
        count+=1
    with urllib.request.urlopen(base+entry['storybook_path']) as response:
        assert response.status==200
        assert markers[name] in response.read().decode(),name
    count+=1
for path,marker in [('/foundations','foundation-slider'),('/gallery/advanced_forms','foundation-button-group'),('/gallery/foundation_controls','foundation-alert-dialog'),('/sessions/sf-142','Session controls'),('/assets/petal.js','RangeInput')]:
    with urllib.request.urlopen(base+path) as response:
        assert response.status==200
        assert marker in response.read().decode(),path
    count+=1
print(f'PASS: {count} HTTP checks for four primitives, variants, Storybook, reused consumers, existing session controls and registered range hook. Browser behavior unverified.')
