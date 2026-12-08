"""HTTP content checks only; browser DOM, clipboard and layout are not exercised."""
from pathlib import Path
import os, urllib.request
base=os.environ.get('BASE_URL','http://127.0.0.1:4000').rstrip('/')
checks=[('/gallery/rich_response','A clear response'),('/gallery/rich_response?variant=streaming','specimen-rich-response-code-1'),('/gallery/rich_response?variant=code','IO.puts'),('/gallery/rich_response?variant=plain','**markers**'),('/gallery/rich_response?variant=empty','No response content yet'),('/gallery/rich_response?variant=restricted','[Image omitted]'),('/gallery/streaming_response?variant=complete','Source text'),('/gallery/streaming_response?variant=failed','Partial text is retained'),('/workbench','Streaming response'),('/storybook/interaction/rich_response','A clear response'),('/storybook/interaction/streaming_response','Source text'),('/storybook/examples/ai_workbench','Streaming response'),('/gallery/code_block','data-code-source'),('/assets/app.css','.rich-response'),('/assets/hooks.js','copyGeneration')]
lines=[]
for path,expected in checks:
 with urllib.request.urlopen(base+path,timeout=20) as r:
  body=r.read().decode();assert r.status==200 and expected in body,(path,expected)
 if path.endswith('variant=restricted'):
  import re
  match=re.search(r'<div id="specimen-rich-response"[\s\S]*?</div>',body)
  assert match and '<img' not in match[0] and 'href="https:' not in match[0]
 lines.append('HTTP 200: '+path+': PASS')
Path('evidence/rich-response-http-smoke.txt').write_text('\n'.join(lines)+'\n');print('\n'.join(lines))
