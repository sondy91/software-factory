"""HTTP rendering checks only; no browser interaction is executed."""
from pathlib import Path
import urllib.request
base='http://127.0.0.1:4000'
checks=[('/foundations','Choice capabilities')]
for variant in ['multiple','multiple_empty','multiple_limit','multiple_disabled','remote','remote_disabled']:
    checks.append(('/gallery/combobox?variant='+variant,'Output channels' if variant.startswith('multiple') else 'Assigned worker'))
checks += [('/storybook/foundations/combobox','data-remote-event'),('/gallery/advanced_forms','settings[model]'),('/sessions/sf-142','Session controls'),('/assets/petal.js','Search unavailable. Try again.')]
for path,marker in checks:
    with urllib.request.urlopen(base+path) as response:
        assert response.status==200
        assert marker in response.read().decode(),path
print(f'PASS: {len(checks)} HTTP checks for choice extensions, Storybook, shared consumers and bundled request adapter. Browser acceptance remains pending.')
