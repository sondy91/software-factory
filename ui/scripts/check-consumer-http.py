"""HTTP delivery check for the independent package consumer; no browser is operated."""
from pathlib import Path
import subprocess,urllib.request,time,os
root=Path(__file__).resolve().parents[1];app=root/'apps/consumer_smoke'
env=os.environ.copy();env['MIX_ENV']='test'
expr='Application.put_env(:phoenix, :serve_endpoints, true); {:ok, _} = Application.ensure_all_started(:consumer_smoke)'
with open('/tmp/ui-consumer-http-server.log','w') as log:
 server=subprocess.Popen(['mix','run','--no-start','--no-deps-check','--no-halt','-e',expr],cwd=app,env=env,stdout=log,stderr=subprocess.STDOUT)
 try:
  for _ in range(120):
   if server.poll() is not None:raise RuntimeError(Path(log.name).read_text()[-1000:])
   try:
    with urllib.request.urlopen('http://127.0.0.1:4100/',timeout=1) as response:assert b'Independent consumer' in response.read()
    break
   except Exception:time.sleep(.15)
  else:raise RuntimeError('consumer did not become ready: '+Path(log.name).read_text()[-1000:])
  for file in ['hooks.mjs','liveforge_ui.css']:
   with urllib.request.urlopen('http://127.0.0.1:4100/liveforge-ui/'+file) as response:
    assert response.read()==(root/'packages/liveforge_ui/priv/static'/file).read_bytes()
  print('PASS 3 independent consumer HTTP checks: endpoint plus exact installed package CSS/hooks over HTTP. Browser acceptance pending.')
 finally:
  server.terminate()
  try:server.wait(timeout=10)
  except subprocess.TimeoutExpired:server.kill()
