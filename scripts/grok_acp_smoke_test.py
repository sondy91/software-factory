#!/usr/bin/env python3
"""Protocol tests for the Grok ACP smoke client; no model calls."""
import subprocess
import sys
import time
import unittest

from grok_acp_smoke import AcpProbe


class AcpProbeTest(unittest.TestCase):
    def test_collects_updates_and_rejects_agent_tool_requests(self):
        child = r'''
import json, sys
request = json.loads(sys.stdin.readline())
print(json.dumps({"jsonrpc":"2.0","method":"session/update","params":{"update":{"sessionUpdate":"agent_message_chunk","content":{"text":"GROK_ACP_OK"}}}}),flush=True)
print(json.dumps({"jsonrpc":"2.0","id":"tool-1","method":"session/request_permission","params":{}}),flush=True)
answer = json.loads(sys.stdin.readline())
print(json.dumps({"jsonrpc":"2.0","id":request["id"],"result":{"permissionDenied":"error" in answer}}),flush=True)
'''
        process = subprocess.Popen([sys.executable, "-u", "-c", child], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        probe = AcpProbe(process, time.monotonic() + 5)
        try:
            result = probe.request(1, "session/prompt", {})
            self.assertTrue(result["permissionDenied"])
            self.assertEqual(probe.text, "GROK_ACP_OK")
        finally:
            probe.selector.close()
            process.terminate()
            process.wait(timeout=3)
            process.stdin.close()
            process.stdout.close()

    def test_timeout_is_failure(self):
        process = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(3)"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        probe = AcpProbe(process, time.monotonic() + 0.1)
        try:
            with self.assertRaises(TimeoutError):
                probe.request(1, "initialize", {})
        finally:
            probe.selector.close()
            process.terminate()
            process.wait(timeout=3)
            process.stdin.close()
            process.stdout.close()


if __name__ == "__main__":
    unittest.main()
