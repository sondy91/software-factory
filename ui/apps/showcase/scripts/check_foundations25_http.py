"""Start a local Phoenix server, run HTTP rendering checks, then stop that process."""
import subprocess,urllib.request,time
log=open('/tmp/foundation-http-server.log','w')
expr="Application.put_env(:liveforge, LiveforgeWeb.Endpoint, Keyword.put(Application.get_env(:liveforge, LiveforgeWeb.Endpoint), :server, true)); {:ok, _} = Application.ensure_all_started(:liveforge)"
server=subprocess.Popen(['mix','run','--no-start','--no-deps-check','--no-halt','-e',expr],stdout=log,stderr=subprocess.STDOUT)
try:
 for _ in range(150):
  if server.poll() is not None:raise RuntimeError('server exited: '+open(log.name).read()[-1200:])
  try:
   with urllib.request.urlopen('http://127.0.0.1:4000/foundations/lab',timeout=1) as response:
    if response.status==200:break
  except Exception:time.sleep(.15)
 else:raise RuntimeError('server did not become ready: '+open(log.name).read()[-1200:])
 subprocess.run(['python','scripts/foundations25_smoke.py'],check=True)
finally:
 server.terminate()
 try:server.wait(timeout=10)
 except subprocess.TimeoutExpired:server.kill()
 log.close()
