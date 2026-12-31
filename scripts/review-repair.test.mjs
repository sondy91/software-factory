import assert from "node:assert/strict";
import test from "node:test";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { prepareInput } from "./delivery-screen.mjs";
import { drive } from "./repair-worker.mjs";
import { createFollowup, followupText, repairBrief } from "./review-followup.mjs";
import { main, nextStep, requirePass, reviewableCriteria } from "./review-loop.mjs";
import { providerConfig, repairPrompt } from "./review-session.mjs";

const keys = [
  "PATH",
  "CODEX_HOME",
  "FACTORY_REVIEWER_MODEL",
  "FACTORY_REVIEW_BASE_URL",
  "FACTORY_REVIEW_FALLBACK",
  "FACTORY_REVIEW_HANDOFF",
  "FACTORY_REVIEW_HARNESS",
  "FACTORY_REVIEW_LOOP",
];
const id = "7e444266-4adc-4eac-a0ba-2f8455d6e683";
const criteria = "## Acceptance criteria\n\n* a.md has the heading Hello.";
const pr = "https://github.com/sondy91/software-factory/pull/7";

function fixture(t) {
  const root = mkdtempSync(join(tmpdir(), "repair-"));
  const old = Object.fromEntries(keys.map((k) => [k, process.env[k]]));
  t.after(() => {
    for (const k of keys)
      if (old[k] === undefined) delete process.env[k];
      else process.env[k] = old[k];
    rmSync(root, { recursive: true, force: true });
  });
  for (const k of keys.slice(2)) delete process.env[k];
  const workspace = join(root, "work");
  mkdirSync(workspace);
  const git = (...args) =>
    execFileSync("git", ["-c", "user.name=F", "-c", "user.email=f@example.invalid", ...args], {
      cwd: workspace,
      encoding: "utf8",
      env: { PATH: old.PATH, GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_NOSYSTEM: "1" },
    }).trim();
  const write = (name, value) => writeFileSync(join(root, name), JSON.stringify(value));
  const commit = (body) => {
    writeFileSync(join(workspace, "a.md"), body);
    git("add", "a.md");
    git("commit", "-qm", "change");
    return git("rev-parse", "HEAD");
  };
  git("init", "-q", "-b", "factory-eval/" + id);
  git("commit", "-q", "--allow-empty", "-m", "base");
  const base = git("rev-parse", "HEAD");
  const publish = (head) =>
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
  const head = commit("# Helo\n");
  write("run.json", {
    workspace,
    issue_id: id,
    issue_key: "AS-1",
    repo: "sondy91/software-factory",
    base: "main",
    base_sha: base,
  });
  write("commit.json", { commit: head });
  write("report.json", { summary: "Added it.", tests: "Passed." });
  prepareInput(root, { criteria, builder: "builder-1", model: "cloud" }, []);
  publish(head);
  writeFileSync(join(root, "gh"), `#!/bin/sh\ncat "${root}/prs"\n`, { mode: 0o700 });
  process.env.PATH = root + ":" + old.PATH;
  process.env.CODEX_HOME = root;
  process.env.FACTORY_REVIEW_LOOP = "1";
  process.env.FACTORY_REVIEWER_MODEL = "gpt-test";

  const packets = [];
  let n = 0;
  const review = async (report) => {
    n++;
    const result = await main(["run", root], undefined, async ({ model, packet }) => {
      packets.push(structuredClone(packet));
      return { session: "reviewer-" + n, model, tokens: 10, report };
    });
    return main(["post", root, result.approval], async (_, item) => item.id);
  };
  const repair = (body) => {
    const next = commit(body);
    publish(next);
    prepareInput(
      root,
      {
        criteria: "ignored",
        builder: "builder-" + (n + 1),
        model: "cloud",
        repair: { commit: next, report: { summary: "Fixed the heading.", tests: "Passed." } },
      },
      [],
    );
    return next;
  };
  const ledger = () => JSON.parse(readFileSync(join(root, "independent-review.json")));
  return { root, base, head, review, repair, ledger, packets };
}

const blocker = {
  id: "F1",
  severity: "moderate",
  impact: "defect",
  location: "a.md:L1",
  problem: "The heading is misspelled.",
  fix: "Spell the heading Hello.",
  verify: "Read the first line of a.md.",
};
const polish = {
  id: "F2",
  severity: "low",
  impact: "polish",
  location: "a.md:L1",
  problem: "The file has no introduction.",
  fix: "Add an introduction.",
  verify: "Read a.md.",
};
const verdict = (findings, resolved = []) => {
  const ok = !findings.some((f) => f.impact === "defect");
  return {
    verdict: ok ? "pass" : "repair",
    summary: "Reviewed the heading.",
    assessments: [
      {
        number: 1,
        verified: ok,
        file: "a.md",
        basis: "The first line of the new file holds the heading under review.",
      },
    ],
    findings,
    resolved,
  };
};

test("a repaired commit gets a full review and can pass", async (t) => {
  const f = fixture(t);
  assert.equal((await f.review(verdict([blocker, polish]))).next, "repair");
  const tip = f.repair("# Hello\n");
  const result = await f.review(verdict([], ["F1"]));
  assert.equal(result.decision, "pass");
  // The omitted optional finding stays open.
  assert.equal(result.next, "followup");
  assert.match(result.comments[0], /unverified report — Fixed the heading/);
  assert.match(result.comments[1], /Full review after the repair of/);
  assert.match(result.comments[1], /Verified fixes — F1/);
  const packet = f.packets[1];
  assert.equal(packet.from, f.head);
  assert.match(packet.diff, /new file mode/);
  assert.match(packet.repair, /-# Helo/);
  assert.equal(packet.prior[0].findings[0].id, "F1");
  assert.equal(requirePass(f.root, id, "AS-1", f.base, tip), criteria);
  assert.match(repairPrompt, /packet\.reservedIds/);
  assert.doesNotMatch(repairPrompt, /resolved must be an empty array/);
});

test("the loop ends after three rounds and keeps blockers blocking", async (t) => {
  const f = fixture(t);
  const [f3, f4] = ["F3", "F4"].map((id) => ({ ...blocker, id }));
  await f.review(verdict([blocker, f3, f4]));
  f.repair("# Helllo\n");
  const softened = { ...blocker, severity: "low", impact: "polish", problem: "Reworded." };
  const second = await f.review(verdict([softened, f3], ["F4"]));
  assert.equal(second.decision, "repair");
  assert.equal(second.next, "repair");
  assert.deepEqual(f.ledger().rounds[1].report.findings, [blocker, f3]);
  f.repair("# Hellllo\n");
  const third = await f.review(verdict([blocker], ["F3"]));
  assert.equal(third.decision, "repair");
  assert.equal(third.next, "followup");
  f.repair("# Hello\n");
  const fourth = await f.review(verdict([], ["F1"]));
  assert.equal(fourth.decision, "hold");
  assert.equal(fourth.next, "stop");
  assert.equal(f.packets.length, 3);
});

test("a repeated commit is not reviewed again", async (t) => {
  const f = fixture(t);
  await f.review(verdict([blocker]));
  const again = await f.review(verdict([], ["F1"]));
  assert.equal(again.decision, "hold");
  assert.equal(f.packets.length, 1);
});

test("an omitted blocker never passes", async (t) => {
  const g = fixture(t);
  await g.review(verdict([blocker]));
  g.repair("# Hello\n");
  const omitted = await g.review(verdict([]));
  assert.equal(omitted.decision, "hold");
  assert.equal(omitted.next, "followup");
});

test("a clean pass needs nothing more, and manual callers see no next step", async (t) => {
  const f = fixture(t);
  assert.equal((await f.review(verdict([]))).next, "stop");
  delete process.env.FACTORY_REVIEW_LOOP;
  assert.equal((await main(["show", f.root])).next, undefined);
  assert.equal(nextStep({ rounds: [] }), "stop");
});

test("later rounds keep their reviewer or move once to the local one", async (t) => {
  const f = fixture(t);
  await f.review(verdict([blocker]));
  f.repair("# Hello\n");
  process.env.FACTORY_REVIEWER_MODEL = "muse";
  process.env.FACTORY_REVIEW_BASE_URL = "http://127.0.0.1:11434/v1/";
  await assert.rejects(main(["run", f.root]), /another reviewer/);
  await assert.rejects(main(["move", f.root]), /Invalid review fallback/);
  process.env.FACTORY_REVIEW_FALLBACK = JSON.stringify({
    from: "codex",
    reason: "Out of usage.",
    until: 2000,
  });
  assert.equal((await main(["move", f.root])).decision, "handoff");
  await assert.rejects(main(["move", f.root]), /cannot move/);
  assert.equal((await f.review(verdict([], ["F1"]))).decision, "pass");
  assert.equal(f.ledger().rounds[1].model, "muse");
  assert.equal(f.ledger().handoffs[0].model, "gpt-test");
});

function fakeLinear(overrides = {}) {
  const owner = {
    project: { id: "eb5a33c5-cf4e-4c51-8c61-fe60d117b537" },
    assignee: { id: "5d1cde63-c19f-4de7-b168-031ea547bee4" },
  };
  const team = "55b59153-cdcb-427a-aed2-52a5e1c475bb";
  const none = { nodes: [], pageInfo: { hasNextPage: false } };
  const issue = {
    id,
    identifier: "AS-1",
    title: "Add a greeting",
    description: criteria,
    state: { name: "In Progress" },
    labels: none,
    inverseRelations: none,
    ...owner,
    team: {
      id: team,
      states: {
        nodes: [{ id: "3b6f0c3c-c6f9-404c-857d-c363c214bb7a", name: "Backlog" }],
        pageInfo: { hasNextPage: false },
      },
    },
    ...overrides,
  };
  const writes = [];
  const request = async (_, options) => {
    const { query, variables } = JSON.parse(options.body);
    const input = variables.input;
    let data = { issues: { nodes: [issue] } };
    if (input) writes.push(input);
    if (query.includes("issueCreate"))
      data = {
        issueCreate: {
          success: true,
          issue: {
            id: input.id,
            identifier: "AS-2",
            state: { id: input.stateId, name: "Backlog" },
            team: { id: team },
            labels: none,
            ...owner,
          },
        },
      };
    if (query.includes("issueRelationCreate"))
      data = { issueRelationCreate: { success: true, issueRelation: input } };
    if (query.includes("commentCreate"))
      data = {
        commentCreate: {
          success: true,
          comment: {
            id: input.id,
            body: input.body,
            issue: { id: input.issueId },
            parent: { id: input.parentId },
          },
        },
      };
    return { ok: true, json: async () => ({ data }) };
  };
  return { writes, options: { token: "test", request } };
}

test("remaining findings become one follow-up issue and a comment", async (t) => {
  const f = fixture(t);
  await f.review(verdict([blocker, polish]));
  const { writes, options } = fakeLinear();
  const brief = await repairBrief(f.root, options);
  assert.deepEqual(brief.blocking, [blocker]);
  assert.deepEqual(brief.optional, [polish]);
  assert.equal(brief.head, f.head);
  await assert.rejects(createFollowup(f.root, { pr }, options), /needs no follow-up/);
  await assert.rejects(
    repairBrief(f.root, fakeLinear({ description: "changed" }).options),
    /criteria changed/,
  );
  await assert.rejects(
    repairBrief(f.root, fakeLinear({ state: { name: "Backlog" } }).options),
    /In Progress/,
  );
  assert.equal(writes.length, 0);

  const why = "The repair worker made no changes.";
  const made = await createFollowup(f.root, { pr, why }, options);
  assert.equal(made.issue, "AS-2");
  const [issue, relation, comment] = writes;
  assert.equal(issue.title, "Address review findings from AS-1: Add a greeting");
  assert.equal(issue.stateId, "3b6f0c3c-c6f9-404c-857d-c363c214bb7a");
  assert.deepEqual(issue.labelIds, []);
  assert.equal(reviewableCriteria(issue.description).length, 2);
  assert.equal(relation.relatedIssueId, id);
  assert.equal(relation.type, "related");
  assert.equal(comment.issueId, id);
  assert.equal(comment.parentId, f.ledger().thread);
  assert.match(comment.body, /made no changes/);
  assert.match(comment.body, /The heading is misspelled/);
  assert.match(comment.body, /\[AS-2\]\(https:\/\/linear\.app\//);
  await assert.rejects(createFollowup(f.root, { pr, why }, options), /EEXIST/);
  assert.equal(writes.length, 3);
});

test("an uncertain follow-up write is recorded and not repeated", async (t) => {
  const f = fixture(t);
  await f.review(verdict([polish]));
  const { writes, options } = fakeLinear();
  const failing = {
    ...options,
    request: async (url, init) =>
      init.body.includes("issueRelationCreate") ? { ok: false } : options.request(url, init),
  };
  await assert.rejects(createFollowup(f.root, { pr }, failing), /Linear request failed/);
  const saved = JSON.parse(readFileSync(join(f.root, "followup.json")));
  assert.equal(saved.status, "created");
  assert.equal(saved.issue, "AS-2");
  await assert.rejects(createFollowup(f.root, { pr }, options), /EEXIST/);
  assert.equal(writes.length, 1);
});

test("many long findings still fit in one queueable issue", () => {
  const long = "word ".repeat(200);
  const findings = Array.from({ length: 30 }, (_, i) => ({
    ...blocker,
    id: "F" + (i + 1),
    problem: long,
    fix: long,
    verify: long,
  }));
  const text = followupText({ issue: "AS-1", title: "T", pr, findings, rounds: 3, passed: false });
  assert.ok(Buffer.byteLength(text.description) <= 8000);
  assert.match(text.description, /limit of 3 review rounds/);
  assert.match(text.description, /more findings/);
});

function server(ending) {
  const script = `
    const send = (m) => console.log(JSON.stringify(m));
    require("node:readline").createInterface({ input: process.stdin }).on("line", (line) => {
      const m = JSON.parse(line);
      if (m.method === "initialize") send({ id: m.id, result: {} });
      if (m.method === "thread/start") send({ id: m.id, result: { thread: { id: "t1" }, model: "m" } });
      if (m.method === "turn/start") {
        send({ id: m.id, result: { turn: { id: "u1" } } });
        ${ending}
      }
      if (m.id === 9 && m.error) send({ method: "turn/completed", params: { threadId: "t1", turn: { id: "u1", status: "completed" } } });
    });`;
  return [process.execPath, "-e", script];
}

test("the repair driver runs one turn and reports how it ended", async () => {
  const run = (ending, timeout = 10_000) =>
    drive({ command: server(ending), workspace: tmpdir(), prompt: "fix", timeout, env: {} });
  const done = await run(`send({ id: 9, method: "item/tool/call", params: {} });`);
  assert.deepEqual(done, {
    ok: true,
    message: "",
    ended: true,
    session: "t1",
    session_id: "t1-u1",
    model: "m",
  });
  const failed = await run(
    `send({ method: "turn/completed", params: { turn: { id: "u1", status: "failed", error: { message: "limit" } } } });`,
  );
  assert.equal(failed.ok, false);
  assert.equal(failed.message, "limit");
  assert.equal((await run("process.exit(3);")).ok, false);
  assert.match((await run("", 300)).message, /out of time/);
  assert.match(
    (await run(`send({ id: 8, method: "item/tool/requestUserInput" });`)).message,
    /asked for input/,
  );
});

test("the reviewer keeps low effort for hosted and local providers", (t) => {
  const previous = process.env.FACTORY_REVIEW_BASE_URL;
  t.after(() => {
    if (previous === undefined) delete process.env.FACTORY_REVIEW_BASE_URL;
    else process.env.FACTORY_REVIEW_BASE_URL = previous;
  });
  delete process.env.FACTORY_REVIEW_BASE_URL;
  assert.deepEqual(providerConfig(), ["-c", 'model_reasoning_effort="low"']);
  process.env.FACTORY_REVIEW_BASE_URL = "http://127.0.0.1:11434/v1/";
  const local = providerConfig();
  assert.ok(local.includes('model_reasoning_effort="low"'));
  assert.ok(local.includes('model_provider="local"'));
});
