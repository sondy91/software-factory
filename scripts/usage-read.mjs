// Read account usage for one cloud harness and print a normalized reading.
// Output: {"windows":[{"used":42,"resets_at":1798666276}],"exhausted":false} or {"error":"..."}.
import { spawn } from "node:child_process";
import { realpathSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { readGrok } from "./grok-session.mjs";

const fail = (error) => ({ error });
const valid = (w) =>
  Number.isFinite(w.used) && w.used >= 0 && Number.isSafeInteger(w.resets_at) && w.resets_at > 0;

export function codexReading(result) {
  const limits = result?.rateLimits;
  if (!limits || typeof limits !== "object") return fail("Codex reported no usage limits");
  const windows = [limits.primary, limits.secondary]
    .filter((w) => w != null)
    .map((w) => ({
      used: w.usedPercent,
      resets_at: w.resetsAt,
      ...(Number.isSafeInteger(w.windowDurationMins) && w.windowDurationMins > 0
        ? { minutes: w.windowDurationMins }
        : {}),
    }));
  if (!windows.length || !windows.every(valid)) return fail("Codex usage data is incomplete");
  const exhausted =
    result.ordinaryUsageAllowed === false ||
    limits.rateLimitReachedType != null ||
    limits.spendControlReached === true;
  return { windows, exhausted };
}

export function readCodex({ bin = "codex", env = process.env, timeout = 20000 } = {}) {
  return new Promise((resolve) => {
    const allowed = {};
    for (const name of ["PATH", "HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "CODEX_HOME"])
      if (env[name]) allowed[name] = env[name];
    if (!allowed.CODEX_HOME) return resolve(fail("CODEX_HOME is not set"));
    const child = spawn(
      bin,
      ["app-server", "--disable", "apps", "--disable", "plugins", "--disable", "hooks"],
      { env: allowed, stdio: ["pipe", "pipe", "ignore"], cwd: allowed.CODEX_HOME },
    );
    let buffer = "";
    let done = false;
    const finish = (reading) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      child.kill("SIGKILL");
      child.stdout.destroy();
      resolve(reading);
    };
    const timer = setTimeout(() => finish(fail("Codex usage check timed out")), timeout);
    const send = (message) => child.stdin.write(JSON.stringify(message) + "\n");
    child.on("error", () => finish(fail("Codex could not start")));
    child.on("close", () => finish(fail("Codex exited before reporting usage")));
    child.stdin.on("error", () => {});
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", (chunk) => {
      buffer += chunk;
      if (buffer.length > 1_000_000) return finish(fail("Codex usage reply is too large"));
      const lines = buffer.split("\n");
      buffer = lines.pop();
      for (const line of lines) {
        let message;
        try {
          message = JSON.parse(line);
        } catch {
          continue;
        }
        if (message?.method) continue;
        if (message?.id === 1) {
          if (message.error) return finish(fail("Codex refused the usage check"));
          send({ method: "initialized" });
          send({ id: 2, method: "account/rateLimits/read" });
        } else if (message?.id === 2) {
          return finish(
            message.error
              ? fail("Codex could not read account usage")
              : codexReading(message.result),
          );
        }
      }
    });
    send({
      id: 1,
      method: "initialize",
      params: { clientInfo: { name: "software-factory", version: "1" } },
    });
  });
}

export const readers = { codex: readCodex, grok: readGrok };

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const name = process.argv[2];
  const read = Object.hasOwn(readers, name) ? readers[name] : null;
  console.log(JSON.stringify(read ? await read() : fail("Unknown harness")));
}
