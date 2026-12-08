"""HTTP content checks only; does not run browser interactions."""
from pathlib import Path
import os, urllib.request
base=os.environ.get('BASE_URL','http://127.0.0.1:4000').rstrip('/')
checks=[
('/workbench','workbench-split-group'),('/workbench','workbench-overlays-panel-title'),
('/gallery/overlay_primitives','PetalContextMenu'),('/gallery/overlay_primitives?variant=readonly','Changes are unavailable'),('/gallery/overlay_primitives?variant=empty','No session available'),
('/gallery/resizable_workspace','Resize implementation and run output'),('/gallery/resizable_workspace?variant=vertical','data-orientation="vertical"'),('/gallery/resizable_workspace?variant=empty','No implementation selected'),
('/gallery/ai_workbench','workbench-overlays-panel'),('/storybook/examples/ai_workbench','workbench-split'),
('/storybook/interaction/overlay_primitives','PetalPopover'),('/storybook/developer_tools/resizable_workspace','PetalResizable'),
('/gallery?stage=planned','No matching entries'),('/assets/app.css','.resize-workspace'),('/assets/petal.js','workspace:reset')]
lines=[]
for path,expected in checks:
 with urllib.request.urlopen(base+path,timeout=20) as r:
  body=r.read().decode();assert r.status==200 and expected in body,(path,expected)
 lines.append('HTTP 200: '+path+': PASS')
Path('evidence/interactions-http-smoke.txt').write_text('\n'.join(lines)+'\n')
print('\n'.join(lines))
