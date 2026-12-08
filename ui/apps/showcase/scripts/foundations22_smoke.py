"""Read-only HTTP rendering checks, not browser interaction tests."""
import json,urllib.request
from pathlib import Path
base='http://127.0.0.1:4000'
registry=json.loads(Path('registry/components.json').read_text())['components']
names=json.loads(Path('registry/foundations.json').read_text())['fourth_batch']
markers={'alert':'foundation-alert','breadcrumb':'foundation-breadcrumb','toggle_group':'foundation-toggle','field_group':'foundation-field-group','scroll_area':'foundation-scroll','table':'foundation-table','sheet':'foundation-sheet'}
count=0
for entry in registry:
    name=entry['name']
    if name not in names:continue
    for suffix in ['']+['?variant='+v for v in entry['variants']]:
        path='/gallery/'+name+suffix
        with urllib.request.urlopen(base+path) as response:
            body=response.read().decode();assert response.status==200
            assert markers[name] in body,path
        count+=1
    with urllib.request.urlopen(base+entry['storybook_path']) as response:
        assert response.status==200
        assert markers[name] in response.read().decode(),name
    count+=1
for path,marker in [('/foundations','foundation-sheet'),('/gallery/advanced_forms','foundation-field-group'),('/gallery/advanced_forms?variant=readonly','Preview status'),('/factory/tasks','foundation-breadcrumb'),('/gallery/task_queue','foundation-table')]:
    with urllib.request.urlopen(base+path) as response:
        assert response.status==200
        assert marker in response.read().decode(),path
    count+=1
print(f'PASS: {count} HTTP checks across seven primitive entries, variants, Storybook, playground and reused consumers. Browser behavior unverified.')
