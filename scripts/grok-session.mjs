// One confined headless Grok session (ADR 0009). The worker adapter and the
// reviewer share this setup: a dedicated login, a fixed configuration, a
// custom sandbox profile, and cleanup of every process the session starts.
import { spawn, spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import {
  accessSync,
  appendFileSync,
  chmodSync,
  closeSync,
  constants,
  existsSync,
  fstatSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readdirSync,
  readFileSync,
  readSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { basename, delimiter, dirname, isAbsolute, join, sep } from "node:path";
import { pathToFileURL } from "node:url";

export const MODEL = /^grok-[a-z0-9][a-z0-9.-]{0,40}$/;
// Grok 2.0.31 refuses every file-tool edit when it cannot resolve /tmp, and
// opening /tmp would expose other programs' files and sockets. The worker
// edits through the shell instead.
export const WORKER_TOOLS = ["run_terminal_command", "read_file", "list_dir", "grep", "glob"];
// Managing background commands comes with the shell tool. Grok rejects a stray
// edit call by itself, so one need not end the run.
const WORKER_CALLS = [
  ...WORKER_TOOLS,
  "search_replace",
  "write",
  "delete_file",
  "get_command_or_subagent_output",
  "kill_command_or_subagent",
  "wait_commands_or_subagents",
];
const ALLOW = "read_file,grep,list_dir,run_terminal_cmd";
const EDITS = "search_replace,write";
const MCP_TOOLS = "CallMcpTool,GetMcpTools,FetchMcpResource,ListMcpResources";

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
// Resolves with the promise's value, or null once `ms` pass.
const within = (promise, ms) => {
  let timer;
  const late = new Promise((resolve) => (timer = setTimeout(resolve, ms, null)));
  return Promise.race([promise, late]).finally(() => clearTimeout(timer));
};
const inside = (path, root) => path === root || path.startsWith(root + sep);
const real = (path) => {
  try {
    return realpathSync(path);
  } catch {
    return path;
  }
};

// --- Installation and login ---

export function locate(env = process.env) {
  if (!env.HOME || !isAbsolute(env.HOME)) throw Error("HOME is required to find Grok");
  const home = real(env.HOME);
  const base = join(home, ".software-factory");
  const dirs = [...(env.PATH ?? "").split(delimiter), join(home, ".local/bin")];
  const bin = dirs
    .filter((dir) => isAbsolute(dir))
    .map((dir) => join(dir, "grok"))
    .find((path) => {
      try {
        accessSync(path, constants.X_OK);
        return statSync(path).isFile();
      } catch {
        return false;
      }
    });
  return {
    home,
    bin,
    grokHome: join(base, "grok"),
    // Grok unpacks a large runtime here. Commands cannot write to it.
    userHome: join(base, "grok-home"),
    user: env.USER || basename(home),
  };
}

function authEntries(grokHome) {
  const path = join(grokHome, "auth.json");
  if (!lstatSync(path).isFile()) throw Error("unsafe");
  const auth = JSON.parse(readFileSync(path, "utf8"));
  return Object.values(auth).filter((entry) => entry && typeof entry === "object");
}

// Returns null for a usable subscription login, or the reason it is unusable.
export function loginProblem(setup, now = Date.now()) {
  if (!setup.bin) return "Grok is not installed";
  let entries;
  try {
    if (!lstatSync(setup.grokHome).isDirectory()) throw Error("unsafe");
    entries = authEntries(setup.grokHome);
  } catch {
    return "Grok is not signed in. Run: GROK_HOME=~/.software-factory/grok grok login";
  }
  if (entries.length !== 1 || entries[0].auth_mode !== "oidc" || !entries[0].key)
    return "Grok needs exactly one subscription login";
  const expires = Date.parse(entries[0].expires_at);
  if (Number.isFinite(expires) && expires <= now && !entries[0].refresh_token)
    return "The Grok login expired. Run: GROK_HOME=~/.software-factory/grok grok login";
  return null;
}

// Distinctive slices of the Grok login, so a partial copy is caught too.
export function grokSecrets(grokHome) {
  let entries;
  try {
    entries = authEntries(grokHome);
  } catch {
    return [];
  }
  const found = new Set();
  for (const entry of entries)
    for (const value of [entry.key, entry.refresh_token, entry.access_token, entry.id_token]) {
      if (typeof value !== "string" || value.length < 20) continue;
      found.add(value);
      found.add(value.slice(-20));
      // The first segment of a signed token is a shared header.
      const parts = value.split(".");
      for (const part of parts.length === 3 ? parts.slice(1) : parts)
        for (let at = 0; at + 24 <= part.length; at += 24) found.add(part.slice(at, at + 24));
    }
  return [...found];
}

export const leaks = (text, secrets) => secrets.some((secret) => text.includes(secret));

// --- Environment and configuration ---

function toolchain(node = process.execPath) {
  const prefix = dirname(dirname(real(node)));
  if (inside(prefix, "/opt/homebrew") || prefix === "/usr")
    return { path: ["/opt/homebrew/bin"], read: [] };
  return { path: [join(prefix, "bin")], read: [prefix] };
}

export function grokEnv(setup, { temp, marker, extra = {} } = {}) {
  const off = [
    "GROK_AGENT_HOST_HOSTED_MCP",
    "GROK_MANAGED_MCPS_ENABLED",
    "GROK_MANAGED_MCP_GATEWAY_TOOLS_ENABLED",
    "GROK_MEMORY",
    "GROK_WORKFLOWS",
    "GROK_SUBAGENTS",
    "GROK_TELEMETRY_ENABLED",
    "GROK_TELEMETRY_TRACE_UPLOAD",
    "GROK_CURSOR_SESSIONS_ENABLED",
    "GROK_CLAUDE_SESSIONS_ENABLED",
    "GROK_CODEX_SESSIONS_ENABLED",
  ];
  return {
    PATH: [...toolchain().path, "/usr/bin", "/bin", "/usr/sbin", "/sbin"].join(":"),
    HOME: setup.userHome,
    USER: setup.user,
    SHELL: "/bin/bash",
    LANG: "en_US.UTF-8",
    GROK_HOME: setup.grokHome,
    GROK_DISABLE_AUTOUPDATER: "1",
    ...Object.fromEntries(off.map((name) => [name, "0"])),
    GIT_CONFIG_GLOBAL: "/dev/null",
    GIT_CONFIG_NOSYSTEM: "1",
    ...(temp
      ? {
          TMPDIR: temp,
          npm_config_cache: join(temp, "npm"),
          npm_config_update_notifier: "false",
        }
      : {}),
    ...(marker ? { FACTORY_GROK_SESSION: marker } : {}),
    ...extra,
  };
}

const table = (name, values) =>
  `[${name}]\n` +
  Object.entries(values)
    .map(([key, value]) => `${key} = ${JSON.stringify(value)}\n`)
    .join("") +
  "\n";
const off = (names) => Object.fromEntries(names.split(" ").map((name) => [name, false]));

export function configToml(setup, models) {
  const compat = off("agents hooks mcps rules skills");
  return (
    "disable_web_search = true\n\n" +
    table("auth", { disable_api_key_auth: true }) +
    table("cli", off("use_leader session_registry")) +
    table("update", off("check_on_startup")) +
    table("models", { default: models[0], allowed_models: models }) +
    table("managed_mcps", off("enabled gateway_tools_enabled")) +
    table(
      "features",
      off(
        "ask_user_question auto_wake backend_tools campaigns cloud_agents codebase_indexing " +
          "cursor_hook_entries cursor_marketplace cursor_project_policy daemon_feedback_drafts " +
          "feedback image_gen lsp_tools plugin_refresh_on_open send_feedback_tool session_recap " +
          "session_search shared_daemon telemetry title_refresh turn_summary video_gen web_fetch",
      ),
    ) +
    table("harness", { disable_workspace_teleport: true }) +
    table("telemetry", off("otel_enabled trace_upload")) +
    table("diagnostics", off("error_reporting")) +
    ["relay", "memory", "memory_v2", "subagents", "workflows", "goal"]
      .map((name) => table(name, { enabled: false }))
      .join("") +
    table("session", off("load_envrc")) +
    table("plugins", { enabled: [] }) +
    table("compat.claude", compat) +
    table("compat.codex", off("hooks skills")) +
    table("compat.cursor", compat) +
    table("toolset.bash", {
      login_shell_capture: false,
      timeout_secs: 300,
      max_timeout_secs: 600,
    }) +
    table("permission", {
      deny: [
        ...["Read", "Edit", "Write", "Grep"].map((tool) => `${tool}(${setup.grokHome}/**)`),
        "MCPTool",
        "WebFetch",
        "WebSearch",
        "Agent",
      ],
    })
  );
}

const MANAGED = `allowed_mcp_servers = []
allow_managed_mcp_servers_only = true
enable_all_project_mcp_servers = false
strict_known_marketplaces = []
plugin_auto_update = false
allow_managed_hooks_only = true
`;

const SYSTEM = [
  "/bin",
  "/sbin",
  "/usr/bin",
  "/usr/sbin",
  "/usr/lib",
  "/usr/libexec",
  "/usr/share",
  "/System",
  "/private/etc",
  "/dev",
  "/private/var/select",
  "/private/var/db/timezone",
];
const BREW = "/opt/homebrew";
// Git reads its system settings from etc. Other services keep settings there too.
const BREW_ETC = ["gitconfig", "ca-certificates", "openssl@3", "openssl@4"];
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
  ".config",
  ".codex",
  ".claude",
  ".claude.json",
  ".grok/auth.json",
  ".software-factory/linear-key",
  ".software-factory/codex",
  "Library/Keychains",
];

export function sandboxProfile(setup, { workspace, write, temp, input }) {
  const list = (dir) => {
    try {
      return readdirSync(dir);
    } catch {
      return [];
    }
  };
  const tools = toolchain();
  const brew = ["bin", "Cellar", "opt", "lib", "share", "etc"].map((d) => join(BREW, d));
  const read = [...SYSTEM, ...brew, ...tools.read].filter((p) => existsSync(p));
  const base = dirname(setup.grokHome);
  const deny = [
    ...CREDENTIALS.map((p) => join(setup.home, p)),
    ...list(base)
      .map((name) => join(base, name))
      .filter((p) => p !== setup.grokHome && p !== setup.userHome),
    ...list(join(BREW, "etc"))
      .filter((name) => !BREW_ETC.includes(name))
      .map((name) => join(BREW, "etc", name)),
    ...BREW_ETC.filter((n) => n.startsWith("openssl")).map((n) => join(BREW, "etc", n, "private")),
    "/usr/bin/pbpaste",
    "/usr/bin/pbcopy",
  ];
  for (const path of [workspace, temp, input].filter((p) => p !== null)) {
    if (/[*?[\]]/.test(path) || !isAbsolute(path)) throw Error("Unsupported sandbox path");
    if (inside(setup.home, path) || inside(path, base) || deny.some((d) => inside(path, d)))
      throw Error("The sandbox cannot use " + path);
  }
  for (const path of tools.read)
    if (inside(setup.home, path)) throw Error("The Node toolchain cannot contain the home folder");
  return {
    extends: "minimal",
    workspace_write: write,
    restrict_network: true,
    read_only: [...read, input],
    read_write: temp ? [temp] : [],
    deny: [...new Set(deny)].sort(),
  };
}

function replace(path, content) {
  try {
    if (readFileSync(path, "utf8") === content) return;
  } catch {
    // Written below.
  }
  const next = `${path}.${randomUUID()}`;
  writeFileSync(next, content, { mode: 0o600, flag: "wx" });
  renameSync(next, path);
}

const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return error.code === "EPERM";
  }
};

// A worker and a reviewer may overlap, so each role keeps its own profile.
function configure(setup, role, model, profile) {
  const dir = join(setup.grokHome, "factory");
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  const guard = join(dir, "guard");
  for (let tries = 0; ; tries++) {
    try {
      mkdirSync(guard);
      break;
    } catch {
      try {
        if (Date.now() - statSync(guard).mtimeMs > 10_000) rmSync(guard, { recursive: true });
      } catch {
        // Released meanwhile.
      }
      if (tries > 200) throw Error("The Grok profile is busy");
      Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 50);
    }
  }
  const mine = join(dir, role + ".json");
  try {
    const others = [];
    for (const name of readdirSync(dir).filter((n) => n.endsWith(".json"))) {
      const path = join(dir, name);
      let entry;
      try {
        entry = JSON.parse(readFileSync(path, "utf8"));
      } catch {
        entry = {};
      }
      if (!Number.isInteger(entry.pid) || !alive(entry.pid)) rmSync(path, { force: true });
      else if (path === mine) throw Error(`Another Grok ${role} session is running`);
      else others.push(entry);
    }
    const entry = { pid: process.pid, role, model, profile };
    writeFileSync(mine, JSON.stringify(entry), { mode: 0o600 });
    const all = [entry, ...others].sort((a, b) => a.role.localeCompare(b.role));
    replace(
      join(setup.grokHome, "config.toml"),
      configToml(setup, [...new Set(all.map((e) => e.model))]),
    );
    replace(join(setup.grokHome, "managed_config.toml"), MANAGED);
    replace(
      join(setup.grokHome, "sandbox.toml"),
      all.map((e) => table("profiles." + e.role, e.profile)).join(""),
    );
  } finally {
    rmSync(guard, { recursive: true, force: true });
  }
  return () => rmSync(mine, { force: true });
}

// --- Usage ---

export function grokReading(usage) {
  const fail = (error) => ({ error });
  if (!usage || typeof usage !== "object") return fail("Grok reported no usage");
  if (usage.status !== "ok")
    return fail(
      usage.status === "apiKey"
        ? "Grok is using an API key"
        : `Grok reported no subscription usage (${String(usage.status).replace(/[^A-Za-z]/g, "")})`,
    );
  if (usage.partialFailure != null) return fail("Grok usage data is incomplete");
  const resets = typeof usage.resetsAt === "string" ? Date.parse(usage.resetsAt) : NaN;
  const window = { used: usage.usedPercent, resets_at: Math.floor(resets / 1000) };
  if (
    !Number.isFinite(window.used) ||
    window.used < 0 ||
    !Number.isSafeInteger(window.resets_at) ||
    window.resets_at <= 0 ||
    typeof usage.plan !== "string" ||
    !usage.plan ||
    typeof usage.period !== "string" ||
    !usage.period
  )
    return fail("Grok usage data is incomplete");
  const paid = usage.payAsYouGo ?? {};
  let cents = 0;
  if (["limited", "unlimited", "noPersonalLimit"].includes(paid.mode)) cents = paid.usedCents;
  else if (paid.mode !== "disabled") return fail("Grok pay-as-you-go usage is unknown");
  if (!Number.isFinite(cents) || cents < 0) return fail("Grok pay-as-you-go usage is unknown");
  return cents > 0
    ? { windows: [window], exhausted: true, why: "pay-as-you-go spend recorded" }
    : { windows: [window], exhausted: false };
}

function ensureHome(setup) {
  mkdirSync(setup.userHome, { recursive: true, mode: 0o700 });
  if (!lstatSync(setup.userHome).isDirectory()) throw Error("Unsafe Grok home");
}

export async function readGrok({ setup, env = process.env, timeout = 20000 } = {}) {
  try {
    setup ??= locate(env);
    const problem = loginProblem(setup);
    if (problem) return { error: problem };
    ensureHome(setup);
  } catch (error) {
    return { error: error.message };
  }
  return new Promise((resolve) => {
    const child = spawn(setup.bin, ["usage", "--json"], {
      env: grokEnv(setup),
      cwd: setup.userHome,
      stdio: ["ignore", "pipe", "ignore"],
      detached: true,
    });
    let out = "";
    let done = false;
    const finish = (reading) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      try {
        if (child.pid) process.kill(-child.pid, "SIGKILL");
      } catch {
        // Already gone.
      }
      child.stdout.destroy();
      resolve(reading);
    };
    const timer = setTimeout(() => finish({ error: "Grok usage check timed out" }), timeout);
    child.on("error", () => finish({ error: "Grok could not start" }));
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", (chunk) => {
      out += chunk;
      if (out.length > 100_000) finish({ error: "Grok usage reply is too large" });
    });
    child.on("close", (code) => {
      if (code !== 0) return finish({ error: "Grok could not read account usage" });
      try {
        finish(grokReading(JSON.parse(out)));
      } catch {
        finish({ error: "Grok usage reply is unreadable" });
      }
    });
  });
}

// The reset time when a reading shows the limit is reached, else null.
export function limitReached(reading, cutoff = 100) {
  const over = (reading?.windows ?? []).filter((w) => reading.exhausted || w.used >= cutoff);
  if (!over.length) return null;
  return {
    resets_at: Math.max(...over.map((w) => w.resets_at)),
    why: reading.why ?? `${Math.round(Math.max(...over.map((w) => w.used)))}% used`,
  };
}

// --- Process tree ---

function run(command, args) {
  return spawnSync(command, args, {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
    timeout: 10_000,
    env: { PATH: "/usr/bin:/bin:/usr/sbin:/sbin", LC_ALL: "C" },
    cwd: "/",
  });
}

// Lists this user's processes. `marked` holds those carrying a marker in
// their command or environment, or working inside one of `dirs`.
export const hostProcesses = {
  list({ markers, dirs, deep }) {
    const uid = String(process.getuid());
    const flags = process.platform === "darwin" ? "-Eww" : "eww";
    const format = "pid=,ppid=,pgid=,stat=,command=";
    const result =
      process.platform === "darwin"
        ? run("/bin/ps", [deep ? flags : "-ww", "-U", uid, "-o", format])
        : run("ps", [deep ? flags : "ww", "-U", uid, "-o", format]);
    if (result.status !== 0) throw Error("Cannot list processes");
    const rows = [];
    for (const line of result.stdout.split("\n")) {
      const m = /^\s*(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s?(.*)$/.exec(line);
      if (!m || m[4].startsWith("Z")) continue;
      rows.push({
        pid: +m[1],
        ppid: +m[2],
        pgid: +m[3],
        marked: markers.some((marker) => m[5].includes(marker)),
      });
    }
    if (deep) {
      const open = run(process.platform === "darwin" ? "/usr/sbin/lsof" : "lsof", [
        "-nP",
        "-a",
        "-d",
        "cwd",
        "-u",
        uid,
        "-Fpn",
      ]);
      if (!open.stdout) throw Error("Cannot inspect working folders");
      const found = new Set();
      let pid;
      for (const line of open.stdout.split("\n")) {
        if (line[0] === "p") pid = +line.slice(1);
        else if (line[0] === "n" && dirs.some((dir) => inside(line.slice(1), dir))) found.add(pid);
      }
      for (const row of rows) if (found.has(row.pid)) row.marked = true;
    }
    return rows;
  },
};

export function tracker(root, { markers, dirs }, source = hostProcesses) {
  const known = new Set([root]);
  const signal = (pid, name) => {
    try {
      process.kill(pid, name);
    } catch {
      // Already gone.
    }
  };
  const scan = (deep = false) => {
    const rows = source.list({ markers, dirs, deep });
    const byPid = new Map(rows.map((row) => [row.pid, row]));
    // Never touch this process or the ones that started it.
    const spared = new Set([process.pid]);
    for (let at = byPid.get(process.pid); at && !spared.has(at.ppid); at = byPid.get(at.ppid))
      spared.add(at.ppid);
    for (const pid of known) if (!byPid.has(pid)) known.delete(pid);
    for (const row of rows) if (row.marked && !spared.has(row.pid)) known.add(row.pid);
    for (let grew = true; grew;) {
      grew = false;
      for (const row of rows)
        if (
          !known.has(row.pid) &&
          !spared.has(row.pid) &&
          (known.has(row.ppid) || known.has(row.pgid))
        ) {
          known.add(row.pid);
          grew = true;
        }
    }
    return [...known];
  };
  return {
    scan,
    // Returns true once no process of this session is left.
    async end(grace) {
      try {
        if (alive(root) && known.has(root)) {
          scan();
          signal(root, "SIGTERM");
          const until = Date.now() + grace;
          while (Date.now() < until && scan().includes(root)) await sleep(100);
        }
        for (let round = 0; round < 20; round++) {
          let left = scan(true);
          if (!left.length) return true;
          // Freeze first so nothing forks away while the rest is killed.
          for (let pass = 0; pass < 5; pass++) {
            for (const pid of left) signal(pid, "SIGSTOP");
            const next = scan(true);
            if (next.length === left.length) break;
            left = next;
          }
          for (const pid of left) signal(pid, "SIGKILL");
          await sleep(100);
        }
        return scan(true).length === 0;
      } catch {
        signal(-root, "SIGKILL");
        return false;
      }
    },
  };
}

// --- Evidence Grok leaves outside the stream ---

function tail(path, from) {
  let fd;
  try {
    fd = openSync(path, "r");
    const size = fstatSync(fd).size;
    const start = size < from ? 0 : from;
    const buffer = Buffer.alloc(Math.min(size - start, 8 * 1024 * 1024));
    readSync(fd, buffer, 0, buffer.length, size - buffer.length);
    return buffer
      .toString("utf8")
      .split("\n")
      .flatMap((line) => {
        try {
          return [JSON.parse(line)];
        } catch {
          return [];
        }
      });
  } catch {
    return [];
  } finally {
    if (fd !== undefined) closeSync(fd);
  }
}
const size = (path) => {
  try {
    return statSync(path).size;
  } catch {
    return 0;
  }
};

export function evidence(setup, { role, workspace, profile, pid, marks }) {
  const applied = tail(join(setup.grokHome, "sessions/sandbox-events.jsonl"), marks.sandbox).filter(
    (e) => e?.event_type === "ProfileApplied" && real(e.workspace ?? "") === workspace,
  );
  const writable = [
    join(setup.grokHome, "sessions"),
    join(setup.grokHome, "daemon/run", role),
    ...profile.read_write,
    ...(profile.workspace_write ? [workspace] : []),
  ];
  if (
    !applied.length ||
    !applied.every(
      (e) =>
        e.profile === role &&
        e.enforced === true &&
        e.restrict_network === true &&
        Array.isArray(e.read_write_paths) &&
        e.read_write_paths.every((p) => writable.includes(real(p))),
    )
  )
    return "Grok did not confirm the factory sandbox";
  const started = tail(join(setup.grokHome, "logs/unified.jsonl"), marks.log).filter(
    (e) => e?.msg === "agent-host daemon started" && e.pid === pid,
  );
  if (!started.length || !started.every((e) => e.ctx?.hosted_mcp_routing === false))
    return "Grok did not confirm that account connectors are off";
  return null;
}

// --- Stream checks ---

export function startupProblem(event, { model, session, workspace, tools }) {
  if (event?.type !== "system" || event.subtype !== "init") return "Grok sent no startup event";
  if (event.apiKeySource !== "oauth") return "Grok is not using a subscription login";
  if (event.model !== model) return "Grok started another model";
  if (event.session_id !== session) return "Grok started another session";
  if (real(event.cwd ?? "") !== workspace) return "Grok started in another folder";
  if (!Array.isArray(event.mcp_servers) || event.mcp_servers.length)
    return "Grok started an MCP server";
  if (!Array.isArray(event.tools)) return "Grok did not list its tools";
  const extra = event.tools.find((tool) => !tools.includes(tool));
  if (extra !== undefined) return "Grok offered an unexpected tool: " + String(extra).slice(0, 60);
  return null;
}

export function eventProblem(event, { model, session, calls }) {
  if (event?.session_id && event.session_id !== session) return "Grok switched sessions";
  if (event?.parent_tool_use_id) return "Grok started a subagent";
  if (event?.type === "system")
    return event.subtype === "compact_boundary" ? null : "Grok sent an unexpected event";
  if (event?.type === "result") {
    const others = Object.keys(event.modelUsage ?? {}).filter((name) => name !== model);
    if (others.length) return "Grok used another model";
    if (event.usage?.server_tool_use?.web_search_requests) return "Grok searched the web";
    return null;
  }
  if (event?.type !== "assistant" && event?.type !== "user") return "Grok sent an unexpected event";
  if (event.type === "assistant" && event.message?.model !== model)
    return "Grok used another model";
  const content = event.message?.content;
  if (!Array.isArray(content)) return "Grok sent an unexpected event";
  for (const block of content) {
    if (["text", "thinking", "redacted_thinking"].includes(block?.type)) continue;
    if (block?.type === "tool_use" && calls.includes(block.name)) continue;
    if (block?.type === "tool_result" && calls.length) continue;
    return "Grok used an unexpected tool: " + String(block?.name ?? block?.type).slice(0, 60);
  }
  return null;
}

// Shell output arrives as a byte array. Decode it so secrets cannot hide there.
export function readable(event) {
  const content = event?.message?.content;
  if (!Array.isArray(content)) return event;
  const decode = (value) => {
    if (Array.isArray(value))
      return value.length && value.every((n) => Number.isInteger(n) && n >= 0 && n < 256)
        ? Buffer.from(value).toString("utf8")
        : value.map(decode);
    if (value && typeof value === "object")
      return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, decode(v)]));
    return value;
  };
  return {
    ...event,
    message: {
      ...event.message,
      content: content.map((block) => {
        if (block?.type !== "tool_result" || typeof block.content !== "string") return block;
        try {
          return { ...block, content: decode(JSON.parse(block.content)) };
        } catch {
          return block;
        }
      }),
    },
  };
}

export function tokens(usage) {
  const parts = [
    usage?.input_tokens,
    usage?.output_tokens,
    usage?.cache_read_input_tokens ?? 0,
    usage?.cache_creation_input_tokens ?? 0,
  ];
  if (!parts.every((n) => Number.isSafeInteger(n) && n >= 0)) return null;
  return parts.reduce((a, b) => a + b, 0) || null;
}

// --- One session ---

function scratch(root) {
  // Some repository tests reject a space in TMPDIR.
  const base = root ?? (existsSync("/private/tmp") ? "/private/tmp" : tmpdir());
  return realpathSync(mkdtempSync(join(base, "factory-grok-")));
}

function discard(dir) {
  try {
    rmSync(dir, { recursive: true, force: true });
  } catch {
    spawnSync("chmod", ["-R", "u+rwX", dir], { stdio: "ignore" });
    rmSync(dir, { recursive: true, force: true });
  }
}

/**
 * Runs one headless turn. `kind` is "worker" or "review". Resolves only after
 * every process of the session has ended, or `ended` is false.
 * `control.stop(code, message)` ends it early.
 */
export async function grokSession(options) {
  const {
    setup,
    kind,
    model,
    prompt,
    session = randomUUID(),
    timeout,
    maxTurns = 100,
    effort,
    extraEnv,
    onEvent: record = () => {},
    onStart: announce = () => {},
    control = {},
    processes = hostProcesses,
    tempRoot,
    grace = 3000,
    poll = 1000,
  } = options;
  const worker = kind === "worker";
  const role = worker ? "factory" : "factory-review";
  const outcome = {
    session,
    ok: false,
    code: "grok_error",
    message: "",
    ended: true,
    started: false,
    result: null,
    exit: null,
  };
  const fail = (code, message) => Object.assign(outcome, { ok: false, code, message });

  const problem = MODEL.test(model ?? "") ? loginProblem(setup) : "Unsupported Grok model";
  if (problem) return fail("grok_unavailable", problem);

  let dir, release, tree;
  try {
    ensureHome(setup);
    // Refuse to start when cleanup could not be confirmed.
    processes.list({ markers: [], dirs: [], deep: true });
    dir = scratch(tempRoot);
    const input = join(dir, "in");
    const temp = worker ? join(dir, "tmp") : null;
    const workspace = worker ? realpathSync(options.workspace) : join(dir, "empty");
    for (const path of [input, temp, worker ? null : workspace])
      if (path) mkdirSync(path, { mode: 0o700 });
    if (worker && existsSync(join(workspace, ".grok")))
      return fail("grok_refused", "The workspace has its own .grok folder");
    writeFileSync(join(input, "prompt.txt"), prompt, { mode: 0o400 });
    const profile = sandboxProfile(setup, { workspace, write: worker, temp, input });
    release = configure(setup, role, model, profile);
    const marks = {
      sandbox: size(join(setup.grokHome, "sessions/sandbox-events.jsonl")),
      log: size(join(setup.grokHome, "logs/unified.jsonl")),
    };
    const expect = {
      model,
      session,
      workspace,
      tools: worker ? WORKER_TOOLS : [],
      calls: worker ? WORKER_CALLS : [],
    };
    let secrets = grokSecrets(setup.grokHome);

    const args = [
      "--prompt-file",
      join(input, "prompt.txt"),
      "-m",
      model,
      "-s",
      session,
      "--cwd",
      workspace,
      "--sandbox",
      role,
      ...(worker ? ["--always-approve"] : []),
      "--output-format",
      "streaming-messages-json",
      "--max-turns",
      String(maxTurns),
      ...(effort ? ["--effort", effort] : []),
      "--tools",
      // An empty allowlist is ignored. Denying the one allowed tool leaves none.
      worker ? ALLOW : "list_dir",
      "--disallowed-tools",
      worker
        ? MCP_TOOLS + "," + EDITS
        : MCP_TOOLS + "," + ALLOW + "," + EDITS + ",todo_write,exit_plan_mode",
      "--no-subagents",
      "--disable-web-search",
      "--no-memory",
      "--no-plan",
      "--no-auto-update",
      "--verbatim",
      "--background-wait-timeout",
      "60",
    ];

    const child = spawn(setup.bin, args, {
      cwd: workspace,
      env: grokEnv(setup, { temp, marker: session, extra: extraEnv }),
      stdio: ["ignore", "pipe", "pipe"],
      detached: true,
    });
    let spawnError;
    const exited = new Promise((resolve) => {
      child.on("error", (error) => {
        spawnError = error;
        resolve(null);
      });
      child.on("exit", (code) => resolve(code));
    });
    const closed = new Promise((resolve) => child.on("close", resolve));
    if (!child.pid) {
      await exited;
      return fail("grok_unavailable", "Grok could not start: " + (spawnError?.code ?? "error"));
    }

    tree = tracker(
      child.pid,
      {
        markers: [session, dir, `/daemon-${child.pid}.`, `/daemon-${child.pid}-`],
        dirs: [workspace, dir],
      },
      processes,
    );
    let stopped;
    let wake;
    const halted = new Promise((resolve) => (wake = resolve));
    const stop = (code, message, more = {}) => {
      if (stopped) return;
      stopped = { code, message, ...more };
      wake();
    };
    control.stop = stop;
    if (control.pending) stop(...control.pending);

    // A failing recorder must not leave the session running unwatched.
    const guarded = (callback) => (value) => {
      try {
        callback(value);
      } catch {
        stop("grok_refused", "Could not record the Grok session");
      }
    };
    const onEvent = guarded(record);
    const onStart = guarded(announce);

    let buffer = "";
    let bytes = 0;
    let errors = "";
    let refusedStart = false;
    const consume = (line) => {
      if (!line.trim()) return;
      let event;
      try {
        event = JSON.parse(line);
      } catch {
        return stop("grok_refused", "Grok sent an unreadable event");
      }
      event = readable(event);
      if (leaks(JSON.stringify(event), secrets)) {
        onEvent({ type: "redacted", note: "An event held a Grok credential" });
        return stop("grok_leak", "Grok output contained a Grok credential");
      }
      onEvent(event);
      if (stopped) {
        if (event?.type === "result") outcome.result ??= event;
        return;
      }
      if (outcome.result) return stop("grok_refused", "Grok sent events after its result");
      if (!outcome.started && !refusedStart) {
        // A session that fails to start reports an empty startup event.
        if (event?.type === "system" && event.subtype === "init" && !event.session_id) {
          refusedStart = true;
          return;
        }
        const why =
          startupProblem(event, expect) ??
          evidence(setup, { role, workspace, profile, pid: child.pid, marks });
        if (why) return stop("grok_refused", why);
        outcome.started = true;
        onStart(session);
        return;
      }
      if (refusedStart && event?.type !== "result")
        return stop("grok_refused", "Grok continued after a failed start");
      const why = eventProblem(event, expect);
      if (why) return stop("grok_refused", why);
      if (event.type === "result") outcome.result = event;
    };
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", (chunk) => {
      bytes += chunk.length;
      if (bytes > 256 * 1024 * 1024) return stop("grok_refused", "Grok sent too much output");
      const lines = (buffer + chunk).split("\n");
      buffer = lines.pop();
      for (const line of lines) consume(line);
    });
    child.stderr.setEncoding("utf8");
    child.stderr.on("data", (chunk) => (errors = (errors + chunk).slice(-4000)));

    const deadline = setTimeout(() => stop("grok_timeout", "Grok ran out of time"), timeout);
    const watch = setInterval(() => {
      try {
        tree.scan();
      } catch {
        // The final scan decides.
      }
    }, poll);

    await Promise.race([exited, halted]);
    clearTimeout(deadline);
    clearInterval(watch);
    control.stop = () => {};
    const early = stopped;
    outcome.ended = await tree.end(early ? grace : 0);
    outcome.exit = await within(exited, 2000);
    await within(closed, 2000);
    child.stdout.destroy();
    child.stderr.destroy();
    if (buffer.trim()) consume(buffer);

    secrets = [...new Set([...secrets, ...grokSecrets(setup.grokHome)])];
    const clean = (text) => {
      const line = String(text).replace(/\s+/g, " ").trim();
      return leaks(line, secrets)
        ? "Grok reported an error that held a credential"
        : line.slice(0, 500);
    };
    outcome.stderr = leaks(errors, secrets) ? "" : errors;
    const result = outcome.result;
    const reported = Array.isArray(result?.errors) ? result.errors.join("; ") : "";
    const lastError = errors
      .split("\n")
      .filter((line) => line.trim() && !line.startsWith("warning:"))
      .at(-1);

    if (!outcome.ended) return fail("grok_processes", "Grok processes may still be running");
    if (stopped) return Object.assign(fail(stopped.code, stopped.message), stopped);
    if (
      outcome.exit === 0 &&
      outcome.started &&
      result?.subtype === "success" &&
      result.is_error === false &&
      result.stop_reason === "end_turn" &&
      result.session_id === session
    )
      return Object.assign(outcome, { ok: true, code: null, message: "" });
    return fail(
      "grok_error",
      clean(
        reported ||
          (result?.stop_reason && result.stop_reason !== "end_turn"
            ? `Grok stopped: ${result.stop_reason}`
            : "") ||
          lastError ||
          `Grok exited with status ${outcome.exit}`,
      ),
    );
  } catch (error) {
    if (tree && !(outcome.ended = await tree.end(0)))
      return fail("grok_processes", "Grok processes may still be running");
    return fail("grok_unavailable", String(error.message).slice(0, 300));
  } finally {
    release?.();
    if (dir && outcome.ended) {
      try {
        discard(dir);
      } catch {
        // A leftover private temp folder is harmless.
      }
    }
  }
}

export function appendPrivate(path, value) {
  appendFileSync(path, JSON.stringify(value) + "\n", { mode: 0o600 });
}

export function writePrivate(path, value) {
  const next = `${path}.${randomUUID()}`;
  writeFileSync(next, JSON.stringify(value), { mode: 0o600, flag: "wx" });
  chmodSync(next, 0o600);
  renameSync(next, path);
}

// True when any of these files holds part of the Grok login, raw or decoded.
export function filesLeak(paths, secrets) {
  return paths.some((path) => {
    let raw;
    try {
      if (!lstatSync(path).isFile()) return false;
      raw = readFileSync(path, "utf8");
    } catch {
      return false;
    }
    if (leaks(raw, secrets)) return true;
    try {
      return leaks(JSON.stringify(JSON.parse(raw)), secrets);
    } catch {
      return false;
    }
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
  const [mode, ...paths] = process.argv.slice(2);
  const setup = locate();
  if (mode === "login") console.log(JSON.stringify({ problem: loginProblem(setup) }));
  else if (mode === "screen")
    console.log(JSON.stringify({ leak: filesLeak(paths, grokSecrets(setup.grokHome)) }));
  else {
    console.error("Use login or screen <file>...");
    process.exitCode = 2;
  }
}
