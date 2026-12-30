import assert from "node:assert/strict";
import test from "node:test";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { controllerInput, main } from "./review-loop.mjs";

const keys = [
  "PATH",
  "CODEX_HOME",
  "FACTORY_REVIEWER_MODEL",
  "FACTORY_REVIEW_BASE_URL",
  "FACTORY_REVIEW_FALLBACK",
  "FACTORY_REVIEW_HANDOFF",
  "FACTORY_REVIEW_HARNESS",
];

function fixture(t) {
  const root = mkdtempSync(join(tmpdir(), "handoff-"));
  const old = Object.fromEntries(keys.map((k) => [k, process.env[k]]));
  t.after(() => {
    for (const k of keys)
      if (old[k] === undefined) delete process.env[k];
      else process.env[k] = old[k];
    rmSync(root, { recursive: true, force: true });
  });
  for (const k of keys.slice(2)) delete process.env[k];
  const id = "7e444266-4adc-4eac-a0ba-2f8455d6e683";
  const workspace = join(root, "work");
  mkdirSync(workspace);
  const git = (...args) =>
    execFileSync("git", ["-c", "user.name=F", "-c", "user.email=f@example.invalid", ...args], {
      cwd: workspace,
      encoding: "utf8",
      env: { PATH: old.PATH, GIT_CONFIG_GLOBAL: "/dev/null" },
    }).trim();
  git("init", "-q", "-b", "factory-eval/" + id);
  git("commit", "-q", "--allow-empty", "-m", "base");
  const base = git("rev-parse", "HEAD");
  writeFileSync(join(workspace, "a.md"), "# Hello\n");
  git("add", "a.md");
  git("commit", "-qm", "change");
  const head = git("rev-parse", "HEAD");
  const write = (name, value) => writeFileSync(join(root, name), JSON.stringify(value));
  write("run.json", {
    workspace,
    issue_id: id,
    issue_key: "AS-1",
    repo: "sondy91/software-factory",
    base: "main",
    base_sha: base,
  });
  write(
    "review-input.json",
    controllerInput({
      base,
      head,
      criteria: "## Acceptance criteria\n\n* a.md has the heading Hello.",
      builder: "builder",
      model: "cloud",
      files: ["a.md"],
      report: { summary: "Added it.", tests: "Passed." },
    }),
  );
  write("prs", [
    {
      isDraft: true,
      isCrossRepository: false,
      baseRefName: "main",
      baseRefOid: base,
      headRefOid: head,
      statusCheckRollup: [
        { name: "Repository quality", status: "COMPLETED", conclusion: "SUCCESS" },
      ],
    },
  ]);
  writeFileSync(join(root, "gh"), `#!/bin/sh\ncat "${root}/prs"\n`, { mode: 0o700 });
  writeFileSync(
    join(root, "codex"),
    `#!${process.execPath}
require("node:fs").readFileSync(0);
console.log(JSON.stringify({ type: "thread.started", thread_id: "cloud-session" }));
console.log(JSON.stringify({ type: "turn.started" }));
console.log(JSON.stringify({ type: "error", message: "usage limit" }));
process.exitCode = 1;
`,
    { mode: 0o700 },
  );
  process.env.PATH = root + ":" + old.PATH;
  process.env.CODEX_HOME = root;
  return { root, ledger: () => JSON.parse(readFileSync(join(root, "independent-review.json"))) };
}

const move = JSON.stringify({ from: "codex", reason: "Out of usage.", until: 2000 });
const local =
  (session = "local-session") =>
  async ({ model }) => ({
    session,
    model,
    tokens: 10,
    report: {
      verdict: "pass",
      summary: "The heading is present.",
      assessments: [
        {
          number: 1,
          verified: true,
          file: "a.md",
          basis: "The first line of the new file is the heading Hello.",
        },
      ],
      findings: [],
      resolved: [],
    },
  });
function useLocal() {
  process.env.FACTORY_REVIEWER_MODEL = "muse";
  process.env.FACTORY_REVIEW_BASE_URL = "http://127.0.0.1:11434/v1/";
  process.env.FACTORY_REVIEW_FALLBACK = move;
}

test("a confirmed limit moves one interrupted review to the local reviewer", async (t) => {
  const { root, ledger } = fixture(t);
  process.env.FACTORY_REVIEW_HANDOFF = "1";
  const { decision, attempt } = await main(["run", root]);
  assert.equal(decision, "interrupted");
  await assert.rejects(main(["run", root]), /Reconcile/);
  await assert.rejects(main(["handoff", root, "other"]), /No interrupted/);
  await assert.rejects(main(["handoff", root, attempt]), /local reviewer/);
  useLocal();
  assert.equal((await main(["handoff", root, attempt])).decision, "handoff");
  const [kept] = ledger().handoffs;
  assert.equal(kept.session, "cloud-session");
  assert.equal(kept.usageUnknown, true);
  assert.equal(ledger().fallback.from, "codex");
  await assert.rejects(main(["handoff", root, attempt]), /No interrupted/);
  assert.equal((await main(["run", root], undefined, local())).decision, "pass");
  assert.equal(ledger().rounds[0].model, "muse");
});

test("other failures still stop the ledger", async (t) => {
  const { root, ledger } = fixture(t);
  const reset = () => rmSync(join(root, "independent-review.json"));
  assert.equal((await main(["run", root])).decision, "hold");
  reset();

  process.env.FACTORY_REVIEW_HANDOFF = "1";
  const timeout = async () => {
    throw Error("Review failed or timed out. Reconcile before retry.");
  };
  assert.equal((await main(["run", root], undefined, timeout)).decision, "hold");
  reset();

  const first = await main(["run", root]);
  assert.equal((await main(["abandon", root, first.attempt])).decision, "hold");
  assert.equal(ledger().stopped, true);
  reset();

  const second = await main(["run", root]);
  useLocal();
  await main(["handoff", root, second.attempt]);
  assert.equal((await main(["run", root])).decision, "hold");
});

test("the ledger records the Grok harness and keeps it through a handoff", async (t) => {
  const { root, ledger } = fixture(t);
  process.env.FACTORY_REVIEW_HARNESS = "grok";
  await assert.rejects(main(["run", root]), /Grok model/);
  process.env.FACTORY_REVIEWER_MODEL = "grok-4.7";
  delete process.env.CODEX_HOME;
  const seen = [];
  const grok = (options) => {
    seen.push(options.harness);
    return local("grok-session")(options);
  };
  assert.equal((await main(["run", root], undefined, grok)).decision, "pass");
  assert.deepEqual(seen, ["grok"]);
  assert.equal(ledger().harness, "grok");
  assert.equal(ledger().rounds[0].harness, "grok");
  delete process.env.FACTORY_REVIEW_HARNESS;
  await assert.rejects(main(["run", root], undefined, grok), /another harness/);
  rmSync(join(root, "independent-review.json"));

  process.env.FACTORY_REVIEW_HARNESS = "grok";
  process.env.FACTORY_REVIEW_HANDOFF = "1";
  const cut = async () => {
    throw Object.assign(Error("Review failed or timed out. Reconcile before retry."), {
      exited: true,
    });
  };
  const { attempt } = await main(["run", root], undefined, cut);
  delete process.env.FACTORY_REVIEW_HARNESS;
  process.env.CODEX_HOME = root;
  useLocal();
  await main(["handoff", root, attempt]);
  assert.equal(ledger().harness, "ollama");
  assert.equal(ledger().handoffs[0].harness, "grok");
  assert.equal((await main(["run", root], undefined, local())).decision, "pass");
});
