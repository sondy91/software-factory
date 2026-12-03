"""HTTP-only route and asset checks; not browser clipboard/interaction tests."""
from pathlib import Path
import os, urllib.request
base=os.environ.get('BASE_URL','http://127.0.0.1:4000').rstrip('/')
checks=[
('/sessions/sf-142/observe','observe-message-actions-evt-004'),('/sessions/sf-142/observe','Prepare a follow-up'),('/sessions/sf-143/observe','Copy message'),('/sessions/sf-144/observe','Prepare follow-up'),('/sessions/sf-145/observe','MessageClipboard'),
('/gallery/message_actions','specimen-message-actions'),('/gallery/message_actions?variant=operator','evt-001'),('/gallery/message_actions?variant=long','A longer message.'),('/gallery/message_actions?variant=unavailable','Message actions are unavailable'),('/gallery/message_actions?variant=empty','No message selected'),
('/gallery/session_observation','observe-followup-title'),('/storybook/interaction/message_actions','Select text manually'),('/storybook/examples/session_observation','observe-message-actions-evt-001'),
('/assets/app.css','.message-actions__manual'),('/assets/petal.js','Message copied.')]
lines=[]
for path,expected in checks:
 with urllib.request.urlopen(base+path,timeout=20) as r:
  body=r.read().decode();assert r.status==200 and expected in body,(path,expected)
 lines.append('HTTP 200: '+path+': PASS')
Path('evidence/message-actions-http-smoke.txt').write_text('\n'.join(lines)+'\n');print('\n'.join(lines))
