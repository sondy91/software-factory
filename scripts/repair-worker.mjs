// Drive one repair turn through the same worker launcher Symphony uses (ADR 0010).
// The launcher applies the sandbox and strips the environment.
import { spawn } from "node:child_process";
import { readFileSync, realpathSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const launchers = { codex: "./codex-worker.sh", grok: "./grok-worker.sh" };

// Resolves once the launcher has exited. `ended` is false when that is unconfirmed.
export function drive({ command, workspace, prompt, timeout, env, grace = 35_000, log, orphaned }) {
  return new Promise((resolve) => {
    const child = spawn(command[0], command.slice(1), {
      cwd: workspace,
      env,
      stdio: ["pipe", "pipe", "inherit"],
    });
    let thread = null;
    let turn = null;
    let model = null;
    let outcome = null;
    let buffer = "";
    let killer;
    const send = (message) => child.stdin.write(JSON.stringify(message) + "\n");
    const finish = (ok, message = "") => {
      if (outcome) return;
      outcome = { ok, message: String(message).slice(0, 500) };
      clearTimeout(timer);
      clearInterval(watch);
      child.stdin.end();
      killer = setTimeout(() => {
        child.kill("SIGTERM");
        resolve(result(false));
      }, grace);
    };
    const result = (ended) => ({
      ...outcome,
      ended,
      session: thread,
      session_id: thread && turn ? `${thread}-${turn}` : thread,
      model,
    });
    const timer = setTimeout(() => finish(false, "The repair worker ran out of time"), timeout);
    const watch = setInterval(() => {
      if (orphaned?.()) finish(false, "The controller stopped");
    }, 2000);

    const handle = (line) => {
      if (outcome || !line.trim()) return;
      log?.(line);
      let m;
      try {
        m = JSON.parse(line);
      } catch {
        return;
      }
      if (m.method && m.id !== undefined) {
        // The launcher already refuses approvals. Nothing here answers other requests.
        if (/requestUserInput/.test(m.method))
          return finish(false, "The repair worker asked for input");
        return send({ id: m.id, error: { code: -32601, message: "Not supported" } });
      }
      if (m.error && m.id !== undefined)
        return finish(false, m.error.message ?? "The worker refused a request");
      if (m.id === 1) {
        send({ method: "initialized", params: {} });
        send({ id: 2, method: "thread/start", params: { cwd: workspace } });
      } else if (m.id === 2) {
        thread = m.result?.thread?.id ?? null;
        model = m.result?.model ?? null;
        if (typeof thread !== "string") return finish(false, "The worker opened no session");
        send({
          id: 3,
          method: "turn/start",
          params: { threadId: thread, cwd: workspace, input: [{ type: "text", text: prompt }] },
        });
      } else if (m.id === 3) {
        turn = m.result?.turn?.id ?? null;
      } else if (["turn/completed", "turn/failed", "turn/cancelled"].includes(m.method)) {
        const done = m.params?.turn ?? {};
        if (!thread || (m.params?.threadId && m.params.threadId !== thread)) return;
        turn ??= done.id ?? null;
        if (m.method === "turn/completed" && (done.status ?? "completed") === "completed")
          finish(true);
        else finish(false, done.error?.message ?? "The repair turn failed");
      }
    };

    child.stdin.on("error", () => {});
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", (chunk) => {
      const lines = (buffer + chunk).split("\n");
      buffer = lines.pop();
      lines.forEach(handle);
    });
    child.on("error", (error) => {
      finish(false, error.message);
      clearTimeout(killer);
      resolve(result(true));
    });
    child.on("close", () => {
      finish(false, "The worker exited before finishing");
      clearTimeout(killer);
      resolve(result(true));
    });
    for (const signal of ["SIGTERM", "SIGINT", "SIGHUP"])
      process.once(signal, () => finish(false, "The repair worker was stopped"));
    send({
      id: 1,
      method: "initialize",
      params: {
        clientInfo: { name: "software-factory-repair", version: "1" },
        capabilities: { experimentalApi: true },
      },
    });
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const [harness, root, workspace, seconds] = process.argv.slice(2);
  try {
    if (!Object.hasOwn(launchers, harness) || !/^[0-9]+$/.test(seconds ?? ""))
      throw Error("Use <codex|grok> <repair-root> <workspace> <seconds>");
    const parent = process.ppid;
    const result = await drive({
      orphaned: () => process.ppid !== parent,
      command: ["/bin/bash", fileURLToPath(new URL(launchers[harness], import.meta.url))],
      workspace: realpathSync(workspace),
      prompt: readFileSync(join(root, "prompt.md"), "utf8"),
      timeout: Number(seconds) * 1000,
      env: process.env,
      log: (line) => {
        if (line.includes('"item/completed"') || line.includes('"error"'))
          process.stdout.write(line.slice(0, 4000) + "\n");
      },
    });
    writeFileSync(join(root, "outcome.json"), JSON.stringify(result), { mode: 0o600, flag: "wx" });
    process.exit(result.ended ? 0 : 1);
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
}
