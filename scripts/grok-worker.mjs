// Grok worker adapter (ADR 0009). Symphony talks to it as if it were the Codex
// app server. It answers the four requests Symphony sends and runs one headless
// Grok turn. Settings and records live in the run folder, outside the sandbox.
import { randomUUID } from "node:crypto";
import { lstatSync, readdirSync, readFileSync, realpathSync } from "node:fs";
import { basename, dirname, isAbsolute, join } from "node:path";
import { pathToFileURL } from "node:url";
import { guardRequest } from "./codex-sandbox.mjs";
import {
  MODEL,
  appendPrivate,
  grokSecrets,
  grokSession,
  leaks,
  limitReached,
  locate,
  readGrok,
  tokens,
  writePrivate,
} from "./grok-session.mjs";

export const FILES = {
  settings: "grok-settings.json",
  events: "grok-events.jsonl",
  result: "grok-result.json",
};
const REPORTS = ["report", "proposals", "access"].map((n) => `.factory-worker-${n}.json`);
const LIMIT = "usage_limit_exceeded";
export const EDITING = `Working in this sandbox:
- Create, edit, move, and delete files with shell commands, including the worker report files. This session has no separate file-editing tools. That is expected, so do not report it as a problem.
- Put temporary files in "$TMPDIR". A bare mktemp fails here; use mktemp "$TMPDIR/tmp.XXXXXX".`;

export function loadSettings(workRoot, workspace) {
  if (!workRoot || !isAbsolute(workRoot) || basename(workRoot) !== "work")
    throw Error("The Grok adapter needs a factory work root");
  const work = realpathSync(workRoot);
  if (dirname(workspace) !== work) throw Error("The workspace is outside the work root");
  const root = dirname(work);
  const path = join(root, FILES.settings);
  if (!lstatSync(path).isFile()) throw Error("Unsafe Grok settings");
  const s = JSON.parse(readFileSync(path, "utf8"));
  const number = (n, low, high) => Number.isFinite(n) && n >= low && n <= high;
  if (
    !MODEL.test(s.model ?? "") ||
    !number(s.deadline, 0, 1e11) ||
    !number(s.cutoff, 0, 100) ||
    !Number.isInteger(s.max_turns) ||
    !number(s.max_turns, 1, 1000) ||
    (s.effort != null && !/^[a-z]{3,10}$/.test(s.effort))
  )
    throw Error("Invalid Grok settings");
  return { ...s, root };
}

function readRegular(path, max = 8 * 1024 * 1024) {
  try {
    const stat = lstatSync(path);
    return stat.isFile() && stat.size <= max ? readFileSync(path, "latin1") : "";
  } catch {
    return "";
  }
}

// Files written since `since`. Walks the tree itself, because Git would trust
// configuration the worker could have changed.
function* written(dir, since) {
  let entries;
  try {
    entries = readdirSync(dir, { withFileTypes: true });
  } catch {
    return;
  }
  for (const entry of entries) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== ".git") yield* written(path, since);
    } else if (entry.isFile()) {
      try {
        if (lstatSync(path).ctimeMs >= since) yield path;
      } catch {
        // Gone.
      }
    }
  }
}

// True when a report or a file written during the run holds part of the Grok login.
export function workspaceLeaks(workspace, secrets, since = 0) {
  if (!secrets.length) return false;
  for (const name of REPORTS) {
    const raw = readRegular(join(workspace, name));
    let decoded = "";
    try {
      decoded = JSON.stringify(JSON.parse(raw));
    } catch {
      // Validation rejects malformed reports later.
    }
    if (leaks(raw, secrets) || leaks(decoded, secrets)) return true;
  }
  for (const path of written(workspace, since)) if (leaks(readRegular(path), secrets)) return true;
  return false;
}

const limited = (hit) => ({
  ok: false,
  code: LIMIT,
  message: `Grok reached its usage limit (${hit.why}).`,
  resets_at: hit.resets_at,
});

// Runs the single turn of this attempt and returns the record it saved.
export async function runTurn({
  setup,
  settings,
  workspace,
  prompt,
  session,
  turn,
  control,
  extraEnv,
  read = () => readGrok({ setup }),
  start = grokSession,
  every = 180_000,
  options = {},
  now = Date.now,
}) {
  const file = (name) => join(settings.root, FILES[name]);
  const identity = { session_id: `${session}-${turn}`, session, model: settings.model };
  const secrets = grokSecrets(setup.grokHome);
  const save = (outcome) => {
    const record = {
      ...identity,
      status: outcome.ok ? "finished" : "failed",
      code: outcome.ok ? null : outcome.code,
      message: outcome.message ?? "",
      resets_at: outcome.resets_at ?? null,
      processes_ended: outcome.ended === true,
      started: outcome.started === true,
      exit: outcome.exit ?? null,
      tokens: tokens(outcome.result?.usage),
      stderr: outcome.ok ? "" : (outcome.stderr ?? "").slice(-2000),
      finished_at: new Date(now()).toISOString(),
    };
    writePrivate(file("result"), record);
    return record;
  };
  const refused = (code, message) => save({ ok: false, code, message, ended: true });

  // No Grok session starts without a fresh reading.
  const before = await read();
  if (control.pending) return refused(...control.pending);
  if (!before?.windows?.length || before.windows.some((w) => w.resets_at * 1000 <= now()))
    return refused("grok_unavailable", `Grok usage is unknown: ${before?.error ?? "stale"}`);
  const early = limitReached(before, settings.cutoff);
  if (early) return save({ ...limited(early), ended: true });

  const timeout = settings.deadline * 1000 - now();
  if (timeout <= 0) return refused("grok_timeout", "Grok ran out of time");

  // Until the final record replaces this, cleanup is unconfirmed.
  writePrivate(file("result"), { ...identity, status: "running", processes_ended: false });

  const since = Date.now() - 2000;
  let checking = false;
  let misses = 0;
  let over = false;
  const watch = setInterval(async () => {
    if (checking || !control.stop) return;
    checking = true;
    const reading = await read();
    checking = false;
    if (over) return;
    const hit = limitReached(reading);
    misses = reading?.windows?.length ? 0 : misses + 1;
    if (hit) {
      const { code, message, resets_at } = limited(hit);
      control.stop(code, message, { resets_at });
    } else if (misses >= 2)
      control.stop("grok_unavailable", "Grok usage could not be read during the run");
  }, every);

  let outcome;
  try {
    outcome = await start({
      ...options,
      setup,
      kind: "worker",
      model: settings.model,
      prompt: `${prompt.trimEnd()}\n\n${EDITING}\n`,
      session,
      workspace,
      timeout,
      maxTurns: settings.max_turns,
      effort: settings.effort ?? undefined,
      extraEnv,
      control,
      onEvent: (event) => appendPrivate(file("events"), event),
    });
  } finally {
    over = true;
    clearInterval(watch);
  }

  // Grok has no distinct limit error, so look again after a failure.
  if (!outcome.ok && outcome.ended && ["grok_error", "grok_timeout"].includes(outcome.code)) {
    const hit = limitReached(await read());
    if (hit) outcome = { ...outcome, ...limited(hit) };
  }
  const known = [...new Set([...secrets, ...grokSecrets(setup.grokHome)])];
  if (outcome.ended && workspaceLeaks(workspace, known, since))
    outcome = {
      ...outcome,
      ok: false,
      code: "grok_leak",
      message: "The workspace contains a Grok credential",
      resets_at: null,
    };
  return save(outcome);
}

// Serves one Symphony session. Resolves once input ends and the turn is over.
export function serve({ input, output, workspace, run, heartbeat = 30_000 }) {
  return new Promise((resolve) => {
    const session = randomUUID();
    const turn = randomUUID();
    const control = {};
    let opened = false;
    let running = null;
    let closed = false;
    let buffer = "";
    const send = (message) => {
      if (!closed) output(JSON.stringify(message) + "\n");
    };
    const stop = (code, message) => {
      if (control.stop) control.stop(code, message);
      else control.pending ??= [code, message];
    };
    const close = (status) => {
      if (closed) return;
      closed = true;
      stop("grok_stopped", "The controller stopped the Grok run");
      Promise.resolve(running).finally(() => resolve(status));
    };

    const begin = (prompt) => {
      const beat = setInterval(
        () => send({ method: "factory/heartbeat", params: { threadId: session } }),
        heartbeat,
      );
      return Promise.resolve()
        .then(() => run({ prompt, session, turn, control }))
        .catch((error) => ({ status: "failed", code: "grok_error", message: error.message }))
        .then((record) => {
          clearInterval(beat);
          const done = record.status === "finished" && record.processes_ended === true;
          send({
            method: done ? "turn/completed" : "turn/failed",
            params: {
              threadId: session,
              turn: {
                id: turn,
                status: done ? "completed" : "failed",
                ...(done
                  ? {}
                  : {
                      error: { code: record.code, message: String(record.message).slice(0, 500) },
                    }),
              },
            },
          });
        });
    };

    const handle = (line) => {
      if (closed || !line.trim()) return;
      try {
        const { id, method, params = {} } = guardRequest(JSON.parse(line), workspace);
        if (method === "initialize") send({ id, result: { userAgent: "factory-grok" } });
        else if (method === "initialized") return;
        else if (method === "thread/start" && !opened) {
          opened = true;
          send({ id, result: { thread: { id: session } } });
        } else if (method === "turn/start" && opened && !running && params.threadId === session) {
          const prompt = params.input?.[0]?.text;
          if (typeof prompt !== "string" || !prompt.trim()) throw Error("The turn has no prompt");
          send({ id, result: { turn: { id: turn } } });
          running = begin(prompt);
        } else throw Error("Unexpected app server request: " + method);
      } catch (error) {
        process.stderr.write("factory grok: " + error.message + "\n");
        close(1);
      }
    };

    input.setEncoding("utf8");
    input.on("data", (chunk) => {
      const lines = (buffer + chunk).split("\n");
      buffer = lines.pop();
      lines.forEach(handle);
    });
    input.on("end", () => close(0));
    input.on("error", () => close(1));
  });
}

function entry() {
  try {
    return realpathSync(process.argv[1]);
  } catch {
    return "";
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(entry()).href) {
  try {
    const workspace = realpathSync(process.cwd());
    const settings = loadSettings(process.env.FACTORY_EVAL_WORK_ROOT, workspace);
    const setup = locate();
    const binding = process.env.FACTORY_EVAL_RUN_BINDING;
    // Stay out of the workspace, where every process counts as the worker's.
    process.chdir(settings.root);
    process.stdout.on("error", () => process.stdin.emit("end"));
    for (const signal of ["SIGTERM", "SIGINT", "SIGHUP"])
      process.on(signal, () => process.stdin.emit("end"));
    const status = await serve({
      input: process.stdin,
      output: (line) => process.stdout.write(line),
      workspace,
      run: (turn) =>
        runTurn({
          ...turn,
          setup,
          settings,
          workspace,
          extraEnv: binding ? { FACTORY_EVAL_RUN_BINDING: binding } : {},
        }),
    });
    process.exit(status);
  } catch (error) {
    process.stderr.write("factory grok: " + error.message + "\n");
    process.exit(1);
  }
}
