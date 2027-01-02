// Relay between Symphony and the Codex app server. Symphony always sends the
// legacy sandbox fields, which allow reads anywhere. This relay swaps them for
// a named permission profile that hides the home directory from the worker.
import { spawn, spawnSync } from "node:child_process";
import {
  existsSync,
  lstatSync,
  readdirSync,
  realpathSync,
  renameSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, sep } from "node:path";
import { pathToFileURL } from "node:url";

export const PROFILE = "factory";

// Always denied, even when absent at launch.
const CREDENTIALS = [
  ".ssh",
  ".gnupg",
  ".aws",
  ".azure",
  ".kube",
  ".docker",
  ".netrc",
  ".npmrc",
  ".git-credentials",
  ".software-factory",
  ".codex/auth.json",
  ".config/gh",
  ".config/gcloud",
  ".claude",
  ".claude.json",
  "Library/Keychains",
];

// Toolchains and harmless Git settings the worker's checks need.
const TOOLCHAINS = [
  ".local/bin",
  ".local/share/mise",
  ".mix",
  ".hex",
  ".gitconfig",
  ".config/git",
  ".codex/packages",
];

const inside = (path, root) => path === root || path.startsWith(root + sep);

function real(path) {
  try {
    return realpathSync(path);
  } catch {
    return path;
  }
}

export function deniedPaths({ home, workspace, codexHome, readable = [] }) {
  home = real(home);
  workspace = real(workspace);
  if (inside(home, workspace)) throw Error("The workspace cannot contain the home directory");
  const keep = [workspace, ...TOOLCHAINS.map((p) => join(home, p)), ...readable.map(real)];
  const denied = new Set();
  const walk = (dir) => {
    let names;
    try {
      names = readdirSync(dir);
    } catch {
      return;
    }
    for (const name of names) {
      const path = join(dir, name);
      if (keep.includes(path)) continue;
      if (keep.some((k) => inside(k, path))) {
        walk(path);
        continue;
      }
      let target = path;
      try {
        if (lstatSync(path).isSymbolicLink()) target = real(path);
      } catch {
        continue;
      }
      // A stray link must not hide the workspace or a toolchain.
      if (keep.some((k) => inside(k, target) || inside(target, k))) continue;
      denied.add(path);
    }
  };
  walk(home);
  const covered = (path) => [...denied].some((d) => inside(path, d));
  for (const path of [...CREDENTIALS.map((p) => join(home, p)), real(codexHome)]) {
    if (inside(workspace, path)) throw Error("The workspace cannot sit inside " + path);
    if (!covered(path)) denied.add(path);
  }
  return [...denied].sort();
}

export function profileArgs(paths) {
  const filesystem = paths.map((p) => JSON.stringify(p) + '="deny"').join(",");
  return [
    // Codex would otherwise list every denied path in the model prompt.
    "-c",
    "include_permissions_instructions=false",
    "-c",
    "include_environment_context=false",
    "-c",
    `default_permissions="${PROFILE}"`,
    "-c",
    `permissions.${PROFILE}={extends=":workspace",filesystem={${filesystem}},network={enabled=false}}`,
  ];
}

// Observed launch evidence: only a confirmed thread/start result counts.
// The controller records an attempt solely from this file; configured
// model intent is never treated as execution evidence.
export function confirmationPayload(result) {
  if (!result || typeof result.model !== "string" || !result.model) return null;
  if (!["openai", "local"].includes(result.modelProvider)) return null;
  return {
    harness: "codex",
    model: result.model,
    provider: result.modelProvider,
    permission_profile: result.activePermissionProfile?.id ?? null,
    observed_at: new Date().toISOString(),
  };
}

export function writeConfirmation(path, result) {
  const payload = confirmationPayload(result);
  // Each confirmed thread/start is a distinct launch; a re-launch into
  // the same run directory (adopt) must replace the earlier evidence,
  // not be silently dropped in favour of the first launch.
  if (!payload || !path) return false;
  const temporary = path + ".tmp." + process.pid;
  writeFileSync(temporary, JSON.stringify(payload), { mode: 0o600 });
  renameSync(temporary, path);
  return true;
}

// Only the four requests Symphony sends may pass.
export function guardRequest(message, workspace, model) {
  const { method, params = {} } = message;
  if (method === undefined) return message;
  if (method === "initialize" || method === "initialized") return message;
  if (method !== "thread/start" && method !== "turn/start")
    throw Error("Blocked app server request: " + method);
  if (params.cwd && real(params.cwd) !== real(workspace))
    throw Error("Blocked a request outside the workspace");
  const kept =
    method === "thread/start"
      ? { cwd: workspace, dynamicTools: [], ...(model ? { model } : {}) }
      : { threadId: params.threadId, input: params.input, cwd: workspace };
  return { ...message, params: { ...kept, approvalPolicy: "never", permissions: PROFILE } };
}

// A local run must start on the selected model and provider.
export function wrongModel(result, expected) {
  return Boolean(expected) && (result.model !== expected || result.modelProvider !== "local");
}

// A hosted run with a configured model must start on that model.
export function wrongHostedModel(result, expected) {
  return Boolean(expected) && (result.model !== expected || result.modelProvider === "local");
}

export function hostedModel(env) {
  const model = env.FACTORY_EVAL_CODEX_MODEL;
  if (!model) return undefined;
  if (env.FACTORY_EVAL_LOCAL_MODEL) throw Error("A local run cannot pin a hosted model");
  if (!/^(?:gpt|codex|o[0-9])[a-z0-9.-]{0,60}$/.test(model)) throw Error("Invalid Codex model");
  return model;
}

export const EFFORTS = new Set(["none", "minimal", "low", "medium", "high", "xhigh"]);

export function codexEffort(env) {
  const effort = env.FACTORY_EVAL_CODEX_EFFORT;
  if (!effort) return undefined;
  if (env.FACTORY_EVAL_LOCAL_MODEL) throw Error("A local run cannot pin a hosted effort");
  if (!EFFORTS.has(effort)) throw Error("Invalid Codex effort");
  return effort;
}

export function effortArgs(effort) {
  return effort ? ["-c", `model_reasoning_effort="${effort}"`] : [];
}

// Symphony approves escalation requests when the policy is "never". Refuse them here.
export function refusal(message) {
  if (message.id === undefined || !/approv/i.test(message.method ?? "")) return null;
  return { id: message.id, error: { code: -32000, message: "Approval refused" } };
}

// Split on newlines only. JSON strings may hold other Unicode separators.
function lines(stream, each) {
  let buffer = "";
  stream.setEncoding("utf8");
  stream.on("data", (chunk) => {
    const parts = (buffer + chunk).split("\n");
    buffer = parts.pop();
    parts.forEach(each);
  });
}

function relay(command, workspace, expected, hosted) {
  const child = spawn(command[0], command.slice(1), { stdio: ["pipe", "pipe", "inherit"] });
  const stop = (code, reason) => {
    stopping = true;
    if (reason) process.stderr.write("factory sandbox: " + reason + "\n");
    child.kill("SIGTERM");
    setTimeout(() => child.kill("SIGKILL"), 2000).unref();
    process.exitCode = code;
    process.stdin.destroy();
  };
  const send = (message) => child.stdin.write(JSON.stringify(message) + "\n");
  let starting;
  let confirmed = false;
  let stopping = false;

  child.on("error", (error) => stop(1, error.message));
  child.stdin.on("error", () => {});
  process.stdout.on("error", () => stop(0));
  for (const signal of ["SIGTERM", "SIGINT", "SIGHUP"]) process.on(signal, () => stop(143));
  child.on("close", (code) => {
    process.stdin.destroy();
    if (!stopping) process.exitCode = code ?? 1;
  });

  lines(process.stdin, (line) => {
    if (!line.trim()) return;
    try {
      const message = guardRequest(JSON.parse(line), workspace, hosted);
      if (message.method === "thread/start") starting = message.id;
      if (message.method === "turn/start" && !confirmed)
        throw Error("Turn requested before the sandbox was confirmed");
      send(message);
    } catch (error) {
      stop(1, error.message);
    }
  });
  process.stdin.on("end", () => {
    child.stdin.end();
    stop(process.exitCode ?? 0);
  });

  lines(child.stdout, (line) => {
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      process.stdout.write(line + "\n");
      return;
    }
    if (starting !== undefined && message.id === starting && !message.method && message.result) {
      if (message.result.activePermissionProfile?.id !== PROFILE)
        return stop(1, "Codex did not apply the factory permission profile");
      if (wrongModel(message.result, expected))
        return stop(1, "Codex did not start the selected local model");
      if (wrongHostedModel(message.result, hosted))
        return stop(1, "Codex did not start the selected model " + hosted);
      confirmed = true;
      try {
        writeConfirmation(process.env.FACTORY_EVAL_LAUNCH_CONFIRMATION, message.result);
      } catch {
        // Confirmation is evidence, not a turn gate; the controller raises
        // if the file is missing when it records the attempt.
      }
    }
    const answer = refusal(message);
    if (answer) send(answer);
    else process.stdout.write(line + "\n");
  });
}

function settings(env, codex, workspace) {
  const readable = [env.FACTORY_EVAL_HEX_BUNDLE, env.FACTORY_EVAL_HEX_INSTALLER].filter(Boolean);
  // Codex re-executes helpers that ship beside its binary.
  readable.push(dirname(real(codex)));
  return { home: env.HOME, workspace, codexHome: env.CODEX_HOME, readable };
}

if (process.argv[1] && import.meta.url === pathToFileURL(real(process.argv[1])).href) {
  const [mode, ...rest] = process.argv.slice(2);
  const workspace = realpathSync(process.cwd());
  try {
    if (mode === "--probe") {
      // Usage: codex-sandbox.mjs --probe <codex> <command...>
      const [codex, ...command] = rest;
      const args = profileArgs(deniedPaths(settings(process.env, codex, workspace)));
      const result = spawnSync(codex, ["sandbox", ...args, "-P", PROFILE, "--", ...command], {
        stdio: "inherit",
      });
      process.exitCode = result.status ?? 1;
    } else {
      const args = [
        ...profileArgs(deniedPaths(settings(process.env, mode, workspace))),
        ...effortArgs(codexEffort(process.env)),
      ];
      const expected = process.env.FACTORY_EVAL_LOCAL_MODEL;
      if (expected && existsSync(join(process.env.CODEX_HOME, "auth.json")))
        throw Error("A local model run cannot use hosted credentials");
      relay([mode, ...rest, ...args], workspace, expected, hostedModel(process.env));
    }
  } catch (error) {
    process.stderr.write("factory sandbox: " + error.message + "\n");
    process.exitCode = 1;
  }
}
