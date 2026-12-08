"""HTTP-only branding/theme/login checks. Native browser appearance is not exercised."""
from pathlib import Path
import os,urllib.request
base=os.environ.get('BASE_URL','http://127.0.0.1:4000').rstrip('/')
checks=[('/login','Welcome back'),('/login','Crimson Iron'),('/gallery/theme_picker','Slate &amp; Silver'),('/gallery/brand_logo','Software Factory'),('/gallery/brand_logo?variant=sigil','viewBox="0 0 48 48"'),('/gallery/loading_indicator?variant=brand','Loading…'),('/gallery/loading_indicator?variant=small','role="status"'),('/gallery/form_field?variant=email','type="email"'),('/gallery/form_field?variant=invalid','aria-invalid="true"'),('/gallery/button?variant=loading','aria-busy="true"'),('/gallery/button?variant=outline','Continue'),('/gallery/login_form?variant=invalid','This is an example error'),('/gallery/login_form?variant=loading','Preparing sign-in preview'),('/gallery/login_form?variant=sso','Continue with SSO'),('/gallery/login_form?variant=disabled','disabled'),('/gallery/login_screen','Open full login preview'),('/factory','Login preview')]
for name in ['theme_picker','brand_logo','loading_indicator','form_field','button']:
 checks.append(('/storybook/foundations/'+name,'liveforge-story'))
checks.extend([('/storybook/interaction/login_form','Welcome back'),('/storybook/examples/login_screen','Your software factory'),('/assets/app.css','--primary:#b1122a'),('/assets/storybook.css','data-accent=crimson'),('/assets/petal.js','forge-accent-v2')])
lines=[]
for path,expected in checks:
 with urllib.request.urlopen(base+path,timeout=20) as r:
  body=r.read().decode();assert r.status==200 and expected in body,(path,expected)
 if path=='/login':assert '<form' not in body and 'phx-submit' not in body
 lines.append('HTTP 200: '+path+': PASS')
Path('evidence/darkhold-http-smoke.txt').write_text('\n'.join(lines)+'\n');print('\n'.join(lines));print(f'{len(checks)} checks passed.')
