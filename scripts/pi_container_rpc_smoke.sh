#!/bin/bash
# Probe a read-only Pi installation inside a credential-free, offline container.
# This is a protocol fixture, not a Factory dispatch path.
set -euo pipefail
package=${1:-/opt/homebrew/lib/node_modules/@earendil-works/pi-coding-agent}
image=${FACTORY_WORKER_IMAGE:-factory-worker-spike:1}
[[ $package == /* && $package != *,* && -f "$package/dist/bundle/cli.js" ]] || {
  echo 'Provide an absolute Pi package directory without commas' >&2
  exit 2
}
printf '%s\n' '{"id":"probe","type":"get_state"}' |
  docker run --rm -i --pull=never --network none --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,size=64m \
    --cap-drop ALL --security-opt no-new-privileges \
    --mount "type=bind,src=$package,dst=/opt/pi,readonly" \
    -e HOME=/tmp -e PI_CODING_AGENT_DIR=/tmp/pi \
    "$image" node /opt/pi/dist/bundle/cli.js --mode rpc --no-session \
    --no-tools --no-extensions --no-skills --no-prompt-templates --no-mcp |
  node -e '
    let data = "";
    process.stdin.setEncoding("utf8");
    process.stdin.on("data", chunk => { data += chunk; });
    process.stdin.on("end", () => {
      try {
        const valid = data.split("\n").filter(Boolean).some(line => {
          const record = JSON.parse(line);
          return record.id === "probe" && record.type === "response" &&
            record.command === "get_state" && record.success === true;
        });
        if (!valid) throw new Error("missing RPC response");
        console.log("Pi RPC offline container smoke passed");
      } catch {
        console.error("Pi RPC offline container smoke failed");
        process.exitCode = 1;
      }
    });
  '
