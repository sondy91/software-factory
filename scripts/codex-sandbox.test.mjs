import assert from "node:assert/strict";
import test from "node:test";
import { spawn } from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import {
  deniedPaths,
  codexEffort,
  effortArgs,
  guardRequest,
  hostedModel,
  profileArgs,
  refusal,
  wrongHostedModel,
  wrongModel,
  writeConfirmation,
} from "./codex-sandbox.mjs";

function fixture(t) {
  const home = realpathSync(mkdtempSync(join(tmpdir(), "sandbox-")));
  t.after(() => rmSync(home, { recursive: true, force: true }));
  for (const dir of [
    ".ssh",
    ".codex/packages",
    ".local/share/mise",
    ".local/share/other",
    "state/run/ws",
    "state/other",
    "codex",
  ])
    mkdirSync(join(home, dir), { recursive: true });
  return { home, workspace: join(home, "state/run/ws"), codexHome: join(home, "codex") };
}

test("the profile hides credentials and keeps the workspace and toolchains", (t) => {
  const f = fixture(t);
  symlinkSync(f.home, join(f.home, "loop"));
  const denied = deniedPaths(f);
  for (const path of [
    ".ssh",
    ".aws",
    ".codex/auth.json",
    ".local/share/other",
    "state/other",
    "codex",
  ])
    assert.ok(denied.includes(join(f.home, path)), path);
  for (const path of ["state", "state/run/ws", ".local/share/mise", ".codex/packages", "loop"])
    assert.ok(!denied.includes(join(f.home, path)), path);
  assert.match(profileArgs(denied).at(-1), /network=\{enabled=false\}/);
  assert.throws(() => deniedPaths({ ...f, workspace: f.home }), /home directory/);
});

test("requests are pinned to the profile and escalations are refused", (t) => {
  const { workspace } = fixture(t);
  const start = guardRequest(
    {
      id: 1,
      method: "thread/start",
      params: {
        cwd: workspace,
        sandbox: "danger-full-access",
        approvalPolicy: "on-request",
        config: {},
      },
    },
    workspace,
  );
  assert.deepEqual(start.params, {
    cwd: workspace,
    dynamicTools: [],
    approvalPolicy: "never",
    permissions: "factory",
  });
  const turn = guardRequest(
    { id: 2, method: "turn/start", params: { threadId: "t", input: [], sandboxPolicy: {} } },
    workspace,
  );
  assert.equal(turn.params.permissions, "factory");
  assert.equal(turn.params.sandboxPolicy, undefined);
  assert.throws(() => guardRequest({ id: 3, method: "command/exec" }, workspace), /Blocked/);
  assert.throws(
    () => guardRequest({ id: 4, method: "turn/start", params: { cwd: "/" } }, workspace),
    /outside/,
  );
  assert.ok(refusal({ id: 5, method: "item/permissions/requestApproval" }).error);
  assert.equal(refusal({ method: "turn/completed" }), null);
});

function relay(f, profile, env = {}, model = "seen") {
  const fake = join(f.home, "fake.mjs");
  writeFileSync(
    fake,
    `#!${process.execPath}
import { createInterface } from "node:readline";
createInterface({ input: process.stdin }).on("line", (line) => {
  const m = JSON.parse(line);
  const out = (v) => console.log(JSON.stringify(v));
  if (m.method === "thread/start") out({ id: m.id, result: { activePermissionProfile: { id: ${JSON.stringify(profile)} }, seen: m.params, model: ${model === "seen" ? "m.params.model" : JSON.stringify(model)}, modelProvider: "openai" } });
  else if (m.method === "turn/start") out({ id: 99, method: "item/commandExecution/requestApproval", params: {} });
  else out({ method: "echo", params: m });
});
`,
    { mode: 0o700 },
  );
  const child = spawn(
    process.execPath,
    [fileURLToPath(new URL("./codex-sandbox.mjs", import.meta.url)), fake],
    {
      cwd: f.workspace,
      env: { HOME: f.home, CODEX_HOME: f.codexHome, PATH: process.env.PATH, ...env },
      stdio: ["pipe", "pipe", "ignore"],
    },
  );
  const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
  return {
    child,
    send: (m) => child.stdin.write(JSON.stringify(m) + "\n"),
    next: async () => JSON.parse((await lines.next()).value),
    exit: new Promise((resolve) => child.on("exit", resolve)),
  };
}

test("a confirmed start records observed launch evidence for the controller", async (t) => {
  const f = fixture(t);
  const confirmation = join(f.home, "launch-confirmation.json");
  const r = relay(f, "factory", {
    FACTORY_EVAL_CODEX_MODEL: "gpt-6.1-terra",
    FACTORY_EVAL_LAUNCH_CONFIRMATION: confirmation,
  });
  r.send({ id: 1, method: "thread/start", params: { cwd: f.workspace } });
  await r.next();
  const evidence = JSON.parse(readFileSync(confirmation, "utf8"));
  assert.equal(evidence.harness, "codex");
  assert.equal(evidence.model, "gpt-6.1-terra");
  assert.equal(evidence.provider, "openai");
  assert.equal(evidence.permission_profile, "factory");
  r.child.stdin.end();
  assert.equal(await r.exit, 0);
});

test("a later confirmed start replaces earlier launch evidence", (t) => {
  const f = fixture(t);
  const confirmation = join(f.home, "launch-confirmation.json");
  const first = {
    model: "gpt-6.1-terra",
    modelProvider: "openai",
    activePermissionProfile: { id: "factory" },
  };
  const second = {
    model: "glimmer1.5:30b-128k",
    modelProvider: "local",
    activePermissionProfile: { id: "factory" },
  };
  assert.equal(writeConfirmation(confirmation, first), true);
  assert.equal(JSON.parse(readFileSync(confirmation, "utf8")).model, "gpt-6.1-terra");
  assert.equal(writeConfirmation(confirmation, second), true);
  assert.equal(JSON.parse(readFileSync(confirmation, "utf8")).model, "glimmer1.5:30b-128k");
});

test("the relay rewrites requests, answers approvals and exits with its input", async (t) => {
  const f = fixture(t);
  const r = relay(f, "factory");
  r.send({
    id: 1,
    method: "thread/start",
    params: { cwd: f.workspace, sandbox: "workspace-write" },
  });
  assert.equal((await r.next()).result.seen.permissions, "factory");
  r.send({ id: 2, method: "turn/start", params: { threadId: "t", input: [] } });
  assert.equal((await r.next()).params.error.message, "Approval refused");
  r.child.stdin.end();
  assert.equal(await r.exit, 0);
});

test("the relay stops when Codex ignores the profile", async (t) => {
  const f = fixture(t);
  const r = relay(f, ":workspace");
  r.send({ id: 1, method: "thread/start", params: { cwd: f.workspace } });
  assert.equal(await r.exit, 1);
});

test("a local run must start on the selected model and provider", () => {
  assert.ok(!wrongModel({ model: "gpt", modelProvider: "openai" }, undefined));
  assert.ok(!wrongModel({ model: "qwen", modelProvider: "local" }, "qwen"));
  assert.ok(wrongModel({ model: "gpt", modelProvider: "local" }, "qwen"));
  assert.ok(wrongModel({ model: "qwen", modelProvider: "openai" }, "qwen"));
});

test("a hosted run starts on the configured model or stops", async (t) => {
  const f = fixture(t);
  const env = { FACTORY_EVAL_CODEX_MODEL: "gpt-6.1-terra" };
  const start = { id: 1, method: "thread/start", params: { cwd: f.workspace, model: "other" } };
  const r = relay(f, "factory", env);
  r.send(start);
  assert.equal((await r.next()).result.seen.model, "gpt-6.1-terra");
  r.child.stdin.end();
  assert.equal(await r.exit, 0);

  const other = relay(f, "factory", env, "gpt-6.3-astra");
  other.send(start);
  assert.equal(await other.exit, 1);

  assert.equal(hostedModel({}), undefined);
  assert.throws(() => hostedModel({ FACTORY_EVAL_CODEX_MODEL: 'x"y' }), /Invalid/);
  assert.throws(() => hostedModel({ ...env, FACTORY_EVAL_LOCAL_MODEL: "qwen" }), /local run/);
  assert.ok(wrongHostedModel({ model: "gpt-1", modelProvider: "local" }, "gpt-1"));
});

test("hosted effort is validated and becomes a Codex config override", () => {
  assert.equal(codexEffort({}), undefined);
  assert.equal(codexEffort({ FACTORY_EVAL_CODEX_EFFORT: "high" }), "high");
  assert.equal(codexEffort({ FACTORY_EVAL_CODEX_EFFORT: "xhigh" }), "xhigh");
  assert.throws(() => codexEffort({ FACTORY_EVAL_CODEX_EFFORT: "max" }), /Invalid/);
  assert.throws(
    () => codexEffort({ FACTORY_EVAL_CODEX_EFFORT: 'high"y', FACTORY_EVAL_LOCAL_MODEL: "qwen" }),
    /local run/,
  );
  assert.deepEqual(effortArgs("high"), ["-c", 'model_reasoning_effort="high"']);
  assert.deepEqual(effortArgs(undefined), []);
});
