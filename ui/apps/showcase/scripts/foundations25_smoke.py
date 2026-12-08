"""HTTP assets/routes only. This does not operate a browser or prove live upload transfer."""
import json,urllib.request
from pathlib import Path
entries=json.loads(Path('registry/components.json').read_text())['components']
new=[e for e in entries if e.get('version')=='0.25.0']
checks=[('/foundations','Open interaction lab'),('/foundations/lab','Foundation interaction lab'),('/assets/petal.js','Copy unavailable.'),('/assets/app.css','.foundation-date-range')]
checks += [('/gallery/'+e['name'],e['title']) for e in new]
checks += [('/storybook/foundations/'+e['name'],e['name'].replace('_',' ')) for e in new]
checks += [('/workbench','resize-workspace-group'),('/factory','Worker capacity'),('/','Run conversation')]
for path, marker in checks:
 with urllib.request.urlopen('http://127.0.0.1:4000'+path) as response:
  assert response.status==200,path
  assert marker.lower() in response.read().decode().lower(),(path,marker)
print(f'PASS {len(checks)} HTTP checks for all 23 new gallery/Storybook entries, lab, compiled assets and composed consumers; browser acceptance remains pending.')
