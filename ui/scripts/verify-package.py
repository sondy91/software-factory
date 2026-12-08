"""Verify that the independently built Hex artifact, rather than workspace source, works in a consumer."""
from pathlib import Path
import os,subprocess,tarfile,tempfile,json,hashlib
root=Path(__file__).resolve().parents[1]
archive=root/'packages/liveforge_ui/liveforge_ui-0.1.0.tar'
consumer=root/'apps/consumer_smoke'
normal=os.environ.copy();normal.pop('LIVEFORGE_UI_PACKAGE_PATH',None);normal['MIX_ENV']='test'
with tempfile.TemporaryDirectory(prefix='liveforge-ui-artifact-') as temp:
 temp=Path(temp);package=temp/'package';package.mkdir()
 with tarfile.open(archive) as outer:outer.extract('contents.tar.gz',temp,filter='data')
 with tarfile.open(temp/'contents.tar.gz') as contents:
  names=contents.getnames()
  assert 'priv/static/hooks.mjs' in names and 'priv/static/liveforge_ui.css' in names
  assert not any(name.startswith(('apps/','vendor/','node_modules/','storybook/')) for name in names)
  contents.extractall(package,filter='data')
 registry=json.loads((package/'registry/components.json').read_text());assert len(registry['components'])==56
 for item in registry['components']:
  assert hashlib.sha256((package/item['source']).read_bytes()).hexdigest()==item['source_sha256'],item['name']
 artifact=normal|{'LIVEFORGE_UI_PACKAGE_PATH':str(package)}
 try:
  subprocess.run(['mix','deps.compile','liveforge_ui','--force'],cwd=consumer,env=artifact,check=True)
  subprocess.run(['mix','test','--no-deps-check'],cwd=consumer,env=artifact,check=True)
 finally:
  subprocess.run(['mix','deps.compile','liveforge_ui','--force'],cwd=consumer,env=normal,check=True)
print('PASS: unpacked Hex artifact compiled and served its own CSS/hooks in an independent Phoenix consumer; all 56 registry source hashes matched. Workspace dependency restored.')
