"""HTTP-only route/content checks; does not verify browser interactions."""
from pathlib import Path
import os, urllib.request
base=os.environ.get('BASE_URL','http://127.0.0.1:4000').rstrip('/')
checks=[
('/sessions/sf-142/observe','sf-142-attempt-1'),('/sessions/sf-143/observe','sf-143-run-1'),('/sessions/sf-144/observe','workspace directory still exists'),('/sessions/sf-145/observe','Verification passed'),('/sessions/missing/observe','Session not found'),
('/sessions/sf-142','Open conversation and event workspace'),('/factory','Observe active session'),
('/gallery/session_conversation','Read-only session messages'),('/gallery/session_conversation?variant=empty','No conversation messages yet'),('/gallery/session_conversation?variant=long','review the linked tool event'),('/gallery/session_observation','observe-split-group'),
('/storybook/execution/session_conversation','Read-only session messages'),('/storybook/examples/session_observation','observe-summary'),
('/assets/app.css','.observation-message'),('/assets/storybook.css','.session-observation')]
lines=[]
for path,expected in checks:
 with urllib.request.urlopen(base+path,timeout=20) as r:
  body=r.read().decode();assert r.status==200 and expected in body,(path,expected)
 lines.append('HTTP 200: '+path+': PASS')
Path('evidence/observation-http-smoke.txt').write_text('\n'.join(lines)+'\n');print('\n'.join(lines))
