import assert from "node:assert/strict";
import test from "node:test";
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { PassThrough } from "node:stream";
import { fileURLToPath } from "node:url";
import {
  WORKER_TOOLS,
  grokReading,
  grokSecrets,
  grokSession,
  limitReached,
  locate,
  loginProblem,
  readGrok,
  readable,
  sandboxProfile,
  tokens,
} from "./grok-session.mjs";
import { reviewSession } from "./review-session.mjs";
import { loadSettings, runTurn, serve, workspaceLeaks } from "./grok-worker.mjs";

const scripts = dirname(fileURLToPath(import.meta.url));
const credential = ["fixture", "x".repeat(30) + "q7".repeat(20), "z".repeat(40)].join(".");
const usage = (usedPercent = 20, more = {}) => ({
  status: "ok",
  plan: "Plan",
  period: "weekly",
  usedPercent,
  resetsAt: new Date(Date.now() + 3_600_000).toISOString(),
  payAsYouGo: { mode: "unlimited", usedCents: 0 },
  ...more,
});

// A stand-in for the grok binary. Its behavior comes from fake.json.
const fake = `#!${process.execPath}
const fs = require("node:fs"), path = require("node:path");
const home = process.env.GROK_HOME;
const plan = JSON.parse(fs.readFileSync(path.join(home, "fake.json"), "utf8"));
const args = process.argv.slice(2);
if (args[0] === "usage") {
  const count = path.join(home, "reads");
  const n = fs.existsSync(count) ? +fs.readFileSync(count, "utf8") : 0;
  fs.writeFileSync(count, String(n + 1));
  const next = plan.usage[Math.min(n, plan.usage.length - 1)];
  if (!next) process.exit(1);
  console.log(JSON.stringify(next));
  process.exit(0);
}
const arg = (name) => args[args.indexOf(name) + 1];
const session = arg("-s"), model = arg("-m"), cwd = arg("--cwd"), role = arg("--sandbox");
const prompt = fs.readFileSync(arg("--prompt-file"), "utf8");
fs.writeFileSync(path.join(home, "seen.json"), JSON.stringify({ args, env: process.env, prompt, files: fs.readdirSync(cwd) }));
const log = (file, value) => {
  fs.mkdirSync(path.dirname(path.join(home, file)), { recursive: true });
  fs.appendFileSync(path.join(home, file), JSON.stringify(value) + "\\n");
};
if (!plan.noSandbox) log("sessions/sandbox-events.jsonl", {
  event_type: "ProfileApplied", profile: role, workspace: cwd, enforced: true, restrict_network: true,
  read_write_paths: [path.join(home, "sessions"), ...(plan.writable || [])],
});
log("logs/unified.jsonl", { msg: "agent-host daemon started", pid: process.pid, ctx: { hosted_mcp_routing: !!plan.connectors } });
const send = (event) => console.log(JSON.stringify({ session_id: session, ...event }));
const say = (content) => send({ type: "assistant", message: { model, content } });
send({ type: "system", subtype: "init", apiKeySource: "oauth", model, cwd, mcp_servers: [],
  tools: role === "factory" ? ${JSON.stringify(WORKER_TOOLS)} : [], ...plan.init });
for (const [name, body] of Object.entries(plan.write || {})) fs.writeFileSync(path.join(cwd, name), body);
for (const content of plan.say || [[{ type: "text", text: "done" }]]) say(content);
if (plan.hang) {
  const child = require("node:child_process").spawn(process.execPath, ["-e", "setInterval(()=>{},1000)"], { detached: true, stdio: "ignore" });
  fs.writeFileSync(path.join(home, "pids.json"), JSON.stringify([process.pid, child.pid]));
  process.on("SIGTERM", () => {});
  setInterval(() => {}, 1000);
} else {
  if (plan.stderr) console.error(plan.stderr);
  if (!plan.noResult) send({ type: "result", subtype: "success", is_error: false, stop_reason: "end_turn",
    result: plan.reply ?? "done", usage: { input_tokens: 10, output_tokens: 5 }, modelUsage: { [model]: {} }, ...plan.result });
  process.exitCode = plan.exit || 0;
}
`;

const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};

function fixture(t, plan = {}) {
  const base = realpathSync(mkdtempSync(join(tmpdir(), "grok-test-")));
  const home = join(base, "home");
  const grokHome = join(home, ".software-factory/grok");
  const root = join(base, "run");
  const workspace = join(root, "work/AS-1");
  const temp = join(base, "temp");
  for (const dir of [grokHome, join(home, "bin"), workspace, temp])
    mkdirSync(dir, { recursive: true });
  writeFileSync(join(home, "bin/grok"), fake, { mode: 0o700 });
  const auth = (entry = {}) =>
    writeFileSync(
      join(grokHome, "auth.json"),
      JSON.stringify({ account: { auth_mode: "oidc", key: credential, ...entry } }),
    );
  auth();
  const set = (next) =>
    writeFileSync(join(grokHome, "fake.json"), JSON.stringify({ usage: [usage()], ...next }));
  set(plan);
  const read = (name) => JSON.parse(readFileSync(join(grokHome, name), "utf8"));
  const pids = () => (existsSync(join(grokHome, "pids.json")) ? read("pids.json") : []);
  t.after(() => {
    for (const pid of pids()) if (alive(pid)) process.kill(pid, "SIGKILL");
    rmSync(base, { recursive: true, force: true });
  });
  // Stands in for ps, which the worker sandbox blocks.
  const processes = {
    list: ({ deep }) =>
      pids()
        .filter(alive)
        .map((pid, i) => ({ pid, ppid: 1, pgid: pid, marked: deep || i === 0 })),
  };
  const setup = locate({ HOME: home, PATH: join(home, "bin"), USER: "fixture" });
  const options = { processes, tempRoot: temp, grace: 200, poll: 50 };
  writeFileSync(
    join(root, "grok-settings.json"),
    JSON.stringify({
      model: "grok-4.7",
      deadline: Math.floor(Date.now() / 1000) + 60,
      cutoff: 80,
      max_turns: 10,
      effort: null,
    }),
  );
  const settings = loadSettings(join(root, "work"), workspace);
  const turn = (more = {}) =>
    runTurn({
      setup,
      settings,
      workspace,
      prompt: "Do the task",
      session: "s1",
      turn: "t1",
      control: {},
      options,
      ...more,
    });
  const session = (more = {}) =>
    grokSession({
      setup,
      kind: "worker",
      model: "grok-4.7",
      prompt: "Do the task",
      workspace,
      timeout: 20_000,
      ...options,
      ...more,
    });
  return {
    options,
    base,
    home,
    root,
    workspace,
    temp,
    setup,
    auth,
    set,
    read,
    pids,
    turn,
    session,
  };
}

test("only a subscription login with complete usage counts", async (t) => {
  const f = fixture(t);
  assert.equal(loginProblem(f.setup), null);
  assert.equal((await readGrok({ setup: f.setup })).windows[0].used, 20);
  f.auth({ auth_mode: "api_key" });
  assert.match(loginProblem(f.setup), /subscription/);
  assert.match((await readGrok({ setup: f.setup })).error, /subscription/);
  f.auth({ expires_at: "2020-01-01T00:00:00Z" });
  assert.match(loginProblem(f.setup), /expired/);
  rmSync(join(f.setup.grokHome, "auth.json"));
  assert.match(loginProblem(f.setup), /grok login/);
  assert.match(loginProblem({ ...f.setup, bin: undefined }), /not installed/);

  for (const bad of [
    null,
    { status: "apiKey" },
    usage(10, { partialFailure: "x" }),
    usage(null),
    usage(-1),
    usage(10, { resetsAt: null }),
    usage(10, { plan: "" }),
    usage(10, { period: undefined }),
    usage(10, { payAsYouGo: undefined }),
    usage(10, { payAsYouGo: { mode: "limited" } }),
  ])
    assert.ok(grokReading(bad).error, JSON.stringify(bad));

  assert.equal(limitReached(grokReading(usage(79)), 80), null);
  assert.ok(limitReached(grokReading(usage(80)), 80));
  assert.equal(limitReached(grokReading(usage(99))), null);
  assert.ok(limitReached(grokReading(usage(100))));
  const paid = grokReading(usage(10, { payAsYouGo: { mode: "unlimited", usedCents: 1 } }));
  assert.match(limitReached(paid).why, /pay-as-you-go/);
  assert.equal(grokReading(usage(10, { payAsYouGo: { mode: "disabled" } })).exhausted, false);
});

test("the sandbox writes only to the workspace and a private temp folder", (t) => {
  const f = fixture(t);
  writeFileSync(join(f.home, ".software-factory/linear-key"), "x");
  const paths = { workspace: f.workspace, write: true, temp: f.temp, input: f.root };
  const profile = sandboxProfile(f.setup, paths);
  assert.equal(profile.extends, "minimal");
  assert.equal(profile.restrict_network, true);
  assert.deepEqual(profile.read_write, [f.temp]);
  for (const name of [".ssh", ".grok/auth.json", ".software-factory/linear-key"])
    assert.ok(profile.deny.includes(join(f.home, name)));
  assert.ok(!profile.read_only.some((p) => p === f.home || p.endsWith("/Library")));
  assert.throws(() => sandboxProfile(f.setup, { ...paths, workspace: f.base }));
  assert.throws(() => sandboxProfile(f.setup, { ...paths, workspace: f.setup.grokHome }));
});

test("a finished turn is recorded outside the workspace", async (t) => {
  const f = fixture(t);
  const record = await f.turn({ extraEnv: { FACTORY_EVAL_RUN_BINDING: "b" } });
  assert.equal(record.status, "finished");
  assert.equal(record.session_id, "s1-t1");
  assert.equal(record.processes_ended, true);
  assert.equal(record.tokens, 15);
  assert.deepEqual(JSON.parse(readFileSync(join(f.root, "grok-result.json"))), record);
  assert.equal(readFileSync(join(f.root, "grok-events.jsonl"), "utf8").split("\n").length, 4);
  assert.deepEqual(readdirSync(f.workspace), []);
  assert.deepEqual(readdirSync(f.temp), []);

  const { args, env, prompt } = f.read("seen.json");
  assert.ok(prompt.startsWith("Do the task\n\n"));
  assert.match(prompt, /with shell commands/);
  const list = (flag) => args[args.indexOf(flag) + 1].split(",");
  for (const tool of ["search_replace", "write"]) {
    assert.ok(!list("--tools").includes(tool));
    assert.ok(list("--disallowed-tools").includes(tool));
  }
  assert.equal(env.HOME, f.setup.userHome);
  assert.equal(env.GROK_AGENT_HOST_HOSTED_MCP, "0");
  assert.equal(env.FACTORY_EVAL_RUN_BINDING, "b");
  for (const flag of ["--always-approve", "--no-subagents", "--disable-web-search", "--no-memory"])
    assert.ok(args.includes(flag));
  const config = readFileSync(join(f.setup.grokHome, "config.toml"), "utf8");
  assert.match(config, /disable_api_key_auth = true/);
  assert.ok(config.includes(`Read(${f.setup.grokHome}/**)`));
  assert.match(readFileSync(join(f.setup.grokHome, "sandbox.toml"), "utf8"), /profiles\.factory/);
});

test("an unexpected start or tool stops the session", async (t) => {
  const f = fixture(t);
  const call = (name) => [[{ type: "tool_use", name, input: {} }]];
  for (const [plan, why] of [
    [{ init: { model: "grok-other" } }, /another model/],
    [{ init: { apiKeySource: "user" } }, /subscription/],
    [{ init: { mcp_servers: [{ name: "linear" }] } }, /MCP/],
    [{ init: { tools: [...WORKER_TOOLS, "web_search"] } }, /unexpected tool/],
    [{ noSandbox: true }, /sandbox/],
    [{ writable: [f.home] }, /sandbox/],
    [{ connectors: true }, /connectors/],
    [{ say: call("web_fetch") }, /unexpected tool/],
    [{ result: { modelUsage: { other: {} } } }, /another model/],
  ]) {
    f.set(plan);
    const outcome = await f.session();
    assert.equal(outcome.code, "grok_refused", JSON.stringify(plan));
    assert.match(outcome.message, why);
  }
  mkdirSync(join(f.workspace, ".grok"));
  assert.match((await f.session()).message, /\.grok/);
});

test("only a clean exit after end_turn succeeds", async (t) => {
  const f = fixture(t);
  for (const plan of [
    { exit: 1 },
    { noResult: true },
    { result: { stop_reason: "max_tokens" } },
    { result: { subtype: "error_max_turns", is_error: true } },
    { init: { session_id: "" }, say: [], result: { subtype: "error", is_error: true } },
  ]) {
    f.set(plan);
    const record = await f.turn();
    assert.equal(record.status, "failed");
    assert.equal(record.code, "grok_error", JSON.stringify(plan));
  }
  assert.equal(tokens({ input_tokens: 1 }), null);
});

test("a timeout ends every process of the session", async (t) => {
  const f = fixture(t, { hang: true });
  const outcome = await f.session({ timeout: 1500 });
  assert.equal(outcome.code, "grok_timeout");
  assert.equal(outcome.ended, true);
  assert.equal(f.pids().length, 2);
  assert.ok(!f.pids().some(alive));

  const blind = {
    list() {
      throw Error("Cannot list processes");
    },
  };
  assert.match((await f.session({ processes: blind })).message, /Cannot list/);
});

test("cleanup that cannot be confirmed fails the turn", async (t) => {
  const f = fixture(t);
  let calls = 0;
  const broken = {
    list() {
      if (calls++) throw Error("Cannot list processes");
      return [];
    },
  };
  const outcome = await f.session({ processes: broken });
  assert.equal(outcome.code, "grok_processes");
  assert.equal(outcome.ended, false);
});

test("usage limits stop the turn and carry a reset time", async (t) => {
  const f = fixture(t, { usage: [null] });
  assert.equal((await f.turn()).code, "grok_unavailable");
  f.set({ usage: [usage(85)] });
  const early = await f.turn();
  assert.equal(early.code, "usage_limit_exceeded");
  assert.equal(early.started, false);
  assert.ok(!existsSync(join(f.setup.grokHome, "seen.json")));

  const after = (...readings) => {
    let n = 0;
    return async () => grokReading(readings[Math.min(n++, readings.length - 1)]);
  };
  f.set({ exit: 1 });
  const failed = await f.turn({ read: after(usage(50), usage(100)) });
  assert.equal(failed.code, "usage_limit_exceeded");
  assert.ok(Number.isInteger(failed.resets_at));

  f.set({ hang: true });
  const paid = usage(60, { payAsYouGo: { mode: "unlimited", usedCents: 5 } });
  const during = await f.turn({ read: after(usage(50), paid), every: 50 });
  assert.equal(during.code, "usage_limit_exceeded");
  assert.equal(during.processes_ended, true);
  assert.ok(!f.pids().some(alive));

  const blind = await f.turn({ read: after(usage(50), null), every: 50 });
  assert.equal(blind.code, "grok_unavailable");
});

test("Grok credentials in output or files fail the turn", async (t) => {
  const part = credential.slice(40, 120);
  const f = fixture(t, {
    say: [
      [
        {
          type: "tool_result",
          content: JSON.stringify({ output: [...Buffer.from("out " + part)] }),
        },
      ],
    ],
  });
  assert.equal((await f.turn()).code, "grok_leak");
  assert.ok(!readFileSync(join(f.root, "grok-events.jsonl"), "utf8").includes(part));
  const decoded = readable({
    message: { content: [{ type: "tool_result", content: '{"o":[104,105]}' }] },
  });
  assert.equal(decoded.message.content[0].content.o, "hi");

  f.set({ write: { "notes.txt": "see " + part } });
  assert.equal((await f.turn()).code, "grok_leak");
  const secrets = grokSecrets(f.setup.grokHome);
  assert.equal(workspaceLeaks(f.workspace, secrets, Date.now() + 60_000), false);
  const escaped = `{"summary":"\\u0078${credential.split(".")[1].slice(1)}"}`;
  writeFileSync(join(f.workspace, ".factory-worker-report.json"), escaped);
  assert.equal(workspaceLeaks(f.workspace, [credential.split(".")[1]]), true);

  const cli = (...args) =>
    JSON.parse(
      spawnSync(process.execPath, [join(scripts, "grok-session.mjs"), ...args], {
        encoding: "utf8",
        env: { HOME: f.home, PATH: join(f.home, "bin") },
      }).stdout,
    );
  assert.deepEqual(cli("login"), { problem: null });
  assert.deepEqual(cli("screen", join(f.workspace, "notes.txt")), { leak: true });
  assert.deepEqual(cli("screen", join(f.workspace, "missing")), { leak: false });
});

function bridge(workspace, run) {
  const input = new PassThrough();
  const sent = [];
  let wake = () => {};
  const done = serve({
    input,
    workspace,
    run,
    heartbeat: 10,
    output: (line) => {
      sent.push(JSON.parse(line));
      wake();
    },
  });
  const send = (message) => input.write(JSON.stringify(message) + "\n");
  const next = async (match) => {
    while (!sent.some(match)) await new Promise((resolve) => (wake = resolve));
    return sent.find(match);
  };
  const open = async () => {
    send({ id: 1, method: "initialize", params: {} });
    send({ method: "initialized", params: {} });
    send({ id: 2, method: "thread/start", params: { cwd: workspace } });
    const threadId = (await next((m) => m.id === 2)).result.thread.id;
    send({
      id: 3,
      method: "turn/start",
      params: { threadId, cwd: workspace, input: [{ type: "text", text: "go" }] },
    });
    const turn = (await next((m) => m.id === 3)).result.turn.id;
    return `${threadId}-${turn}`;
  };
  return { input, sent, done, send, next, open };
}

test("the adapter speaks Symphony's protocol", async (t) => {
  const f = fixture(t);
  const run = (turn) => f.turn(turn);
  const good = bridge(f.workspace, run);
  const id = await good.open();
  assert.match(id, /^[a-zA-Z0-9_-]{1,128}$/);
  await good.next((m) => m.method === "turn/completed");
  assert.equal(JSON.parse(readFileSync(join(f.root, "grok-result.json"))).session_id, id);
  good.input.end();
  assert.equal(await good.done, 0);

  f.set({ exit: 1 });
  const bad = bridge(f.workspace, run);
  await bad.open();
  const failed = await bad.next((m) => m.method === "turn/failed");
  assert.equal(failed.params.turn.error.code, "grok_error");
  bad.input.end();
  await bad.done;

  const unsure = bridge(f.workspace, async () => ({ status: "finished", processes_ended: false }));
  await unsure.open();
  await unsure.next((m) => m.method === "turn/failed");
  unsure.send({ id: 4, method: "command/exec", params: {} });
  assert.equal(await unsure.done, 1);

  f.set({ hang: true });
  const stopped = bridge(f.workspace, run);
  await stopped.open();
  await stopped.next((m) => m.method === "factory/heartbeat");
  while (!f.pids().length) await new Promise((resolve) => setTimeout(resolve, 20));
  stopped.input.end();
  await stopped.done;
  const record = JSON.parse(readFileSync(join(f.root, "grok-result.json")));
  assert.equal(record.code, "grok_stopped");
  assert.equal(record.processes_ended, true);
  assert.ok(!f.pids().some(alive));
});

test("the launcher keeps only allowlisted variables", (t) => {
  const f = fixture(t);
  assert.throws(() => loadSettings(f.root, f.workspace), /work root/);
  assert.throws(() => loadSettings(join(f.root, "work"), f.base), /outside/);
  writeFileSync(join(f.home, "bin/node"), "#!/bin/sh\n/usr/bin/env\n", { mode: 0o700 });
  const out = spawnSync("/bin/bash", [join(scripts, "grok-worker.sh")], {
    encoding: "utf8",
    env: {
      PATH: join(f.home, "bin") + ":/usr/bin:/bin",
      HOME: f.home,
      FACTORY_EVAL_WORK_ROOT: join(f.root, "work"),
      LINEAR_API_KEY: "fixture",
      XAI_API_KEY: "fixture",
    },
  }).stdout;
  assert.match(out, /FACTORY_EVAL_WORK_ROOT=/);
  assert.doesNotMatch(out, /API_KEY/);
});

test("the Grok reviewer has no tools and must match the schema", async (t) => {
  const report = {
    verdict: "pass",
    summary: "Fine.",
    assessments: [{ number: 1, verified: true, file: "a.md", basis: "It is there." }],
    findings: [],
    resolved: [],
  };
  const reply = JSON.stringify(report);
  const f = fixture(t, { reply });
  const records = [];
  const review = (more = {}) =>
    reviewSession({
      packet: { controller: {} },
      timeout: 20_000,
      model: "grok-4.7",
      harness: "grok",
      record: (r) => records.push(r),
      grok: { setup: f.setup, ...f.options },
      ...more,
    });
  const done = await review();
  assert.deepEqual(done.report, report);
  assert.equal(done.tokens, 15);
  assert.deepEqual(records, [{ session: done.session }, { tokens: 15 }]);
  const { args, prompt, files } = f.read("seen.json");
  assert.deepEqual(files, []);
  const allowed = args[args.indexOf("--tools") + 1];
  assert.ok(args[args.indexOf("--disallowed-tools") + 1].split(",").includes(allowed));
  assert.ok(!args.includes("--always-approve"));
  assert.equal(args[args.indexOf("--effort") + 1], "low");
  assert.match(prompt, /"additionalProperties":false/);
  assert.match(
    readFileSync(join(f.setup.grokHome, "sandbox.toml"), "utf8"),
    /workspace_write = false/,
  );

  f.set({ reply: "```json\n" + reply + "\n```" });
  assert.deepEqual((await review()).report, report);

  const refused = (error) => error.exited !== true;
  for (const plan of [
    { reply: "Looks good. " + reply },
    { reply: JSON.stringify({ ...report, extra: 1 }) },
    { reply: JSON.stringify({ ...report, verdict: "maybe" }) },
    { reply: JSON.stringify({ ...report, assessments: [{ number: "1" }] }) },
    { reply, result: { usage: {} } },
    { reply, say: [[{ type: "tool_use", name: "read_file", input: {} }]] },
    { reply, init: { tools: ["read_file"] } },
  ]) {
    f.set(plan);
    await assert.rejects(review(), refused, JSON.stringify(plan));
  }
  f.set({ exit: 1, noResult: true });
  await assert.rejects(review(), (error) => error.exited === true);
  f.set({ hang: true });
  await assert.rejects(review({ timeout: 500 }), refused);
});
