import assert from "node:assert/strict";
import test from "node:test";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  knownSecrets,
  prepareInput,
  protectedReason,
  scanSecrets,
  screen,
} from "./delivery-screen.mjs";
import {
  controllerInput,
  main,
  messages,
  ready,
  requirePass,
  reviewRound,
} from "./review-loop.mjs";
import { preflight } from "./factory-preflight.mjs";

const patch = (file, body = "+hello\n", extra = "") =>
  `diff --git a/${file} b/${file}\n${extra}index 1111111..2222222 100644\n--- a/${file}\n+++ b/${file}\n@@ -1 +1 @@\n${body}`;
const check = (diff, options = {}) =>
  screen(Buffer.from(diff), { scan: () => null, secrets: [], ...options });

test("clean diffs pass and risky diffs are held for manual review", () => {
  assert.equal(check(patch("docs/GLOSSARY.md")), null);
  assert.equal(check(patch("console/lib/app.ex")), null);
  assert.match(check(""), /no changes/);
  assert.match(check(patch("a.md", "+" + "x".repeat(262_145))), /larger/);
  assert.equal(check(patch("a.md", "+" + "x".repeat(150_000))), null);
  assert.match(check(patch("a.md", "+x\n".repeat(2001))), /lines/);
  assert.match(check(Array.from({ length: 21 }, (_, i) => patch(`f${i}.md`)).join("")), /files/);
  assert.match(check("diff --git a/a.png b/a.png\nGIT binary patch\nliteral 3\n"), /binary/);
  assert.match(check(patch("a", "+x\n", "new file mode 120000\n")), /symlink/);
  assert.match(check(patch("a b.md")), /file names/);
  assert.match(check(patch("a.md", '+password = "hunter22"\n')), /sensitive/);
  assert.match(check(patch("a.md", "+value-123\n"), { secrets: ["value-123"] }), /credential/);
  assert.equal(
    check(patch("a.md"), { scan: (added) => (added === "hello\n" ? "leak" : null) }),
    "leak",
  );
});

test("negative-test fixtures do not trip the sensitive screen", () => {
  // AS-83: broker leak test with a sentinel Linear token.
  assert.equal(
    check(
      patch("scripts/issue_read_broker_test.exs", '+      "api_key" => "lin_api_must_not_leak"\n'),
    ),
    null,
  );
  // AS-120: loopback endpoint with an embedded-credential fixture.
  assert.equal(
    check(
      patch(
        "scripts/factory_inference_test.exs",
        '+             FactoryInference.endpoint("ollama", endpoint: "http://user@127.0.0.1:11434")\n',
      ),
    ),
    null,
  );
  // AS-110: controller-policy constants and access-rejection fixtures.
  assert.equal(
    check(
      patch("scripts/factory_worker_identity.exs", '+      "credentials" => "controller_only",\n'),
    ),
    null,
  );
  assert.equal(
    check(
      patch(
        "scripts/factory_worker_identity_test.exs",
        '+          %{"credentials" => "hosted"},\n',
      ),
    ),
    null,
  );
  assert.equal(
    check(patch("scripts/factory_worker_identity_test.exs", '+               "api_key" => "no"\n')),
    null,
  );
  // Real-looking secrets still hold.
  assert.match(
    check(patch("a.md", '+      "api_key" => "real-looking-key-9f8e7d6c"\n')),
    /sensitive/,
  );
  assert.match(check(patch("a.md", '+      "secret" => "s3cr3t-value-12345"\n')), /sensitive/);
  assert.match(check(patch("a.md", '+fetch("https://user:pass@example.com/api")\n')), /sensitive/);
});

test("protected paths need manual publishing", () => {
  for (const file of [
    ".github/workflows/quality.yml",
    ".pre-commit-config.yaml",
    "package.json",
    "ui/package-lock.json",
    "console/mix.lock",
    "AGENTS.md",
    "docs/agents.md",
    "eval/WORKFLOW.md",
    "scripts/factory_deliver.exs",
    "scripts/delivery-screen.mjs",
    "scripts/review-loop.mjs",
    "scripts/factory-preflight.mjs",
    "scripts/factory_claim.sh",
    "scripts/factory_repair.exs",
    "scripts/factory_service.exs",
    ".gitleaks.toml",
  ])
    assert.ok(protectedReason(file), file);
  assert.equal(protectedReason("README.md"), null);
  // Feature scripts and their tests are review/CI-guarded, not parked.
  for (const file of [
    "scripts/factory_cli.exs",
    "scripts/factory_queue.exs",
    "scripts/factory_run.exs",
    "scripts/factory_run_state.exs",
    "scripts/operator_approval.exs",
    "scripts/factory_cli_test.exs",
    "scripts/capture-evidence.mjs",
  ])
    assert.equal(protectedReason(file), null, file);
});

test("a missing scanner fails closed", () => {
  const path = process.env.PATH;
  process.env.PATH = "/nonexistent";
  try {
    assert.match(scanSecrets("hello"), /could not run/);
  } finally {
    process.env.PATH = path;
  }
});

const criteria =
  "Do it.\n\n## Acceptance criteria\n\n* The glossary defines run.\n* The glossary defines claim.";
const facts = {
  base: "a".repeat(40),
  head: "b".repeat(40),
  criteria,
  builder: "builder-thread",
  model: "qwen4:35b-a3b-nvfp4-155k",
  files: ["docs/G.md"],
  report: { summary: "Added `docs/G.md`", tests: "npm run qa passed" },
};
const ledger = () => ({
  issue: "AS-1",
  reviewer: "independent",
  rounds: [],
  limit: 8,
  budget: 1000,
  spent: 0,
  deadline: Date.now() + 60000,
});
const verdict = (changes = {}) => ({
  verdict: "pass",
  summary: "The glossary covers both terms.",
  assessments: [
    {
      number: 1,
      verified: true,
      file: "docs/G.md",
      basis: "The first bullet defines `run` as one worker attempt.",
    },
    {
      number: 2,
      verified: true,
      file: "docs/G.md",
      basis: "The second bullet defines claim as an\nexclusive lock.",
    },
  ],
  findings: [],
  resolved: [],
  ...changes,
});
const reviewer =
  (report, session = "review-1") =>
  ({ packet, model }) => {
    assert.equal(packet.controller.worker.trust, "untrusted");
    return { session, model, tokens: 10, report };
  };
const round = (report, input = controllerInput(facts), state = ledger(), session) =>
  reviewRound(state, { ...input, diff: patch("docs/G.md") }, reviewer(report, session));

test("controller evidence passes only with a cited, verified assessment per criterion", () => {
  const state = ledger();
  const result = round(verdict(), undefined, state);
  assert.equal(result.decision, "pass");
  assert.match(
    messages(result)[0],
    /Criterion 1 verified — docs\/G\.md — The first bullet defines run/,
  );
  const gate = { issue: "AS-1", ...facts };
  result.comments = [];
  assert.ok(!ready(state, gate));
  result.comments = ["c1"];
  assert.ok(ready(state, gate));
  assert.ok(!ready(state, { ...gate, head: "c".repeat(40) }));
  assert.throws(
    () => round(verdict(), undefined, state, "review-2"),
    /Invalid controller evidence/,
  );

  const [one, two] = verdict().assessments;
  assert.equal(
    round(verdict({ assessments: [one, { ...two, verified: false, file: "" }] })).decision,
    "hold",
  );
  assert.throws(() => round(verdict({ assessments: [one] })), /Missing criterion assessment/);
  assert.throws(
    () => round(verdict({ assessments: [one, { ...two, file: "other.md" }] })),
    /assessment/,
  );
  assert.throws(
    () => round(verdict({ assessments: [one, { ...two, basis: one.basis }] })),
    /assessment/,
  );
  assert.throws(() => round(verdict(), undefined, ledger(), "builder-thread"), /identity/);
  assert.throws(() => round(verdict(), undefined, { ...ledger(), spent: 1000 }), /budget/);
  const finding = {
    id: "F1",
    severity: "high",
    impact: "defect",
    location: "docs/G.md:L1",
    problem: "Wrong",
    fix: "Fix it",
    verify: "Read it",
  };
  assert.equal(round(verdict({ findings: [finding] })).decision, "repair");
});

test("controller evidence must match the criteria, diff and head", () => {
  const input = controllerInput(facts);
  for (const change of [
    { evidence: [{ criterion: "Other" }, input.evidence[1]] },
    { controller: { ...input.controller, files: ["docs/H.md"] } },
    { controller: { ...input.controller, ci: { ...input.controller.ci, head: facts.base } } },
    {
      controller: { ...input.controller, worker: { ...input.controller.worker, trust: "trusted" } },
    },
  ])
    assert.throws(() => round(verdict(), { ...input, ...change }), /Invalid controller evidence/);
  const hidden = controllerInput({ ...facts, report: { summary: "token = abc", tests: "" } });
  assert.match(hidden.controller.worker.summary, /Withheld/);
});

test("a prepared controller review runs, posts and satisfies the promotion gate", async (t) => {
  const root = mkdtempSync(join(tmpdir(), "delivery-"));
  const saved = { ...process.env };
  t.after(() => {
    process.env.PATH = saved.PATH;
    if (saved.CODEX_HOME === undefined) delete process.env.CODEX_HOME;
    else process.env.CODEX_HOME = saved.CODEX_HOME;
    rmSync(root, { recursive: true, force: true });
  });
  const workspace = join(root, "ws");
  const id = "7e444266-4adc-4eac-a0ba-2f8455d6e683";
  mkdirSync(join(workspace, "docs"), { recursive: true });
  const git = (...args) =>
    execFileSync(
      "git",
      [
        "-c",
        "user.name=F",
        "-c",
        "user.email=f@example.invalid",
        "-c",
        "commit.gpgsign=false",
        ...args,
      ],
      {
        cwd: workspace,
        encoding: "utf8",
        env: { PATH: saved.PATH, GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_NOSYSTEM: "1" },
      },
    ).trim();
  const commit = (body) => {
    writeFileSync(join(workspace, "docs/G.md"), body);
    git("add", ".");
    git("commit", "-qm", "docs: x");
    return git("rev-parse", "HEAD");
  };
  git("init", "-q", "-b", "factory-eval/" + id);
  const base = commit("one\n");
  const head = commit("two\n");
  const write = (name, value) => writeFileSync(join(root, name), JSON.stringify(value));
  write("run.json", {
    workspace,
    issue_id: id,
    issue_key: "AS-1",
    repo: "sondy91/software-factory",
    base: "main",
    base_sha: base,
  });
  write("commit.json", { commit: head });
  write("report.json", facts.report);
  const pr = (conclusion) =>
    write("prs.json", [
      {
        isDraft: true,
        isCrossRepository: false,
        baseRefName: "main",
        baseRefOid: base,
        headRefOid: head,
        statusCheckRollup: [{ name: "Repository quality", status: "COMPLETED", conclusion }],
      },
    ]);
  writeFileSync(join(root, "gh"), '#!/bin/sh\ncat "$(dirname "$0")/prs.json"\n', { mode: 0o700 });
  process.env.PATH = root + ":" + saved.PATH;
  process.env.CODEX_HOME = root;

  assert.throws(
    () =>
      prepareInput(root, { criteria, builder: facts.builder, model: facts.model }, [
        facts.report.summary,
      ]),
    /credential/,
  );
  prepareInput(root, { criteria, builder: facts.builder, model: facts.model });
  pr("FAILURE");
  const failed = await main(["run", root], undefined, reviewer(verdict()));
  assert.equal(failed.decision, "hold");
  assert.match(failed.comments[0], /Invalid controller evidence/);
  rmSync(join(root, "independent-review.json"));

  pr("SUCCESS");
  const passed = await main(["run", root], undefined, reviewer(verdict()));
  assert.equal(passed.decision, "pass");
  await main(["post", root, passed.approval], async (_, item) => item.id);
  assert.equal(requirePass(root, id, "AS-1", base, head), criteria);
  assert.equal(JSON.parse(readFileSync(join(root, "independent-review.json"))).rounds.length, 1);
});

test("automatic delivery rejects criteria the reviewer cannot parse", async (t) => {
  t.after(() => delete process.env.FACTORY_AUTO_DELIVER);
  const id = "7e444266-4adc-4eac-a0ba-2f8455d6e683";
  const eligible = async (description) => {
    const issue = {
      id,
      identifier: "AS-1",
      description,
      state: { name: "Todo" },
      assignee: { id: "5d1cde63-c19f-4de7-b168-031ea547bee4" },
      labels: { nodes: [{ name: "factory-run" }], pageInfo: { hasNextPage: false } },
      inverseRelations: { nodes: [], pageInfo: { hasNextPage: false } },
    };
    const reply = async () => ({
      ok: true,
      json: async () => ({ data: { issues: { nodes: [issue] } } }),
    });
    return (await preflight(id, "fixture", reply, "queue")).eligible;
  };
  assert.ok(await eligible("Acceptance criteria: prose only"));
  process.env.FACTORY_AUTO_DELIVER = "1";
  assert.ok(!(await eligible("Acceptance criteria: prose only")));
  assert.ok(await eligible(criteria));
});

test("Grok instruction files and credentials are screened", (t) => {
  for (const file of ["CLAUDE.local.md", "docs/AGENTS.override.md", ".envrc", ".lsp.json"])
    assert.ok(protectedReason(file), file);
  assert.ok(protectedReason(".cursorignore"));
  assert.ok(protectedReason(".claude-plugin/plugin.json"));
  const home = mkdtempSync(join(tmpdir(), "screen-home-"));
  t.after(() => rmSync(home, { recursive: true, force: true }));
  mkdirSync(join(home, ".software-factory/grok"), { recursive: true });
  const value = "g7".repeat(30);
  writeFileSync(
    join(home, ".software-factory/grok/auth.json"),
    JSON.stringify({ account: { key: value } }),
  );
  const secrets = knownSecrets({ HOME: home });
  assert.match(check(patch("a.md", "+" + value.slice(0, 30) + "\n"), { secrets }), /credential/);
});
