import assert from "node:assert/strict";
import test from "node:test";
import { createHash } from "node:crypto";
import { mkdtempSync, writeFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { reviewRound } from "./review-loop.mjs";

import {
  controllerWriteKey,
  finstrelTargetPreflight,
  finstrelTrackerPreflight,
  lookup,
  preflight,
  queueCandidates,
  reviewCheck,
  titles,
  transition,
  verifyCleanup,
} from "./factory-preflight.mjs";

const issueId = "7e444266-4adc-4eac-a0ba-2f8455d6e683";
const token = "fixture-token";
const teamId = "55b59153-cdcb-427a-aed2-52a5e1c475bb";
const projectId = "eb5a33c5-cf4e-4c51-8c61-fe60d117b537";
const progressId = "55555555-5555-5555-5555-555555555555";
const todoId = "77777777-7777-7777-7777-777777777777";
const reviewId = "66666666-6666-6666-6666-666666666666";

function issue(overrides) {
  return {
    id: issueId,
    identifier: "AS-999",
    description: "Acceptance criteria: update the scratch fixture.",
    state: { name: "Todo" },
    assignee: { id: "5d1cde63-c19f-4de7-b168-031ea547bee4" },
    labels: { nodes: [{ name: "factory-eval" }], pageInfo: { hasNextPage: false } },
    inverseRelations: { nodes: [], pageInfo: { hasNextPage: false } },
    ...overrides,
  };
}

function reply(nodes) {
  return async () => ({ ok: true, json: async () => ({ data: { issues: { nodes } } }) });
}

function transitionIssue(overrides = {}) {
  return issue({
    labels: { nodes: [{ name: "factory-run" }], pageInfo: { hasNextPage: false } },
    project: { id: projectId, slugId: "e5edc669c648" },
    team: {
      id: teamId,
      states: {
        nodes: [
          { id: progressId, name: "In Progress" },
          { id: todoId, name: "Todo" },
          { id: reviewId, name: "In Review" },
        ],
        pageInfo: { hasNextPage: false },
      },
    },
    ...overrides,
  });
}

test("Finstrel tracker preflight checks one selected issue and fails closed", async () => {
  const finstrel = {
    project: { id: "febd24ce-f329-488b-9680-172e43e28c09" },
    team: { id: teamId },
  };
  const selected = issue(finstrel);
  const result = await finstrelTrackerPreflight(issueId, token, async (_url, options) => {
    const { query, variables } = JSON.parse(options.body);
    assert.match(query.trimStart(), /^query /);
    assert.deepEqual(variables, { id: issueId, projectId: finstrel.project.id });
    return reply([selected])();
  });
  assert.deepEqual(result, { issue: "AS-999", trackerEligible: true, reasons: [] });
  const checklist = issue({
    ...finstrel,
    description: "## Acceptance criteria\n- [ ] Verify the synthetic fixture.\n\n## Notes\nNone.",
  });
  assert.equal(
    (await finstrelTrackerPreflight(issueId, token, reply([checklist]))).trackerEligible,
    true,
  );
  for (const bad of [
    issue({ ...finstrel, state: { name: "In Progress" } }),
    issue({ ...finstrel, labels: { nodes: [], pageInfo: { hasNextPage: false } } }),
    issue({ ...finstrel, description: "No criteria provided." }),
    issue({ ...finstrel, description: "## Acceptance criteria\n\n## Notes\nUnrelated text." }),
    issue({ ...finstrel, description: "## Acceptance criteria\n- [ ]\n## Notes\nOther text." }),
    issue({ ...finstrel, description: "Acceptance criteriaMissing: not a heading." }),
    issue({ ...finstrel, assignee: null }),
    issue({ ...finstrel, inverseRelations: { nodes: [], pageInfo: { hasNextPage: true } } }),
  ]) {
    assert.equal(
      (await finstrelTrackerPreflight(issueId, token, reply([bad]))).trackerEligible,
      false,
    );
  }
  for (const bad of [
    issue({ ...finstrel, project: { id: projectId } }),
    issue({ ...finstrel, team: { id: issueId } }),
  ]) {
    await assert.rejects(
      finstrelTrackerPreflight(issueId, token, reply([bad])),
      /project and team/,
    );
  }
});

test("Finstrel target preflight binds selected eligible issue to the verified repository and base", async () => {
  const sha = "a".repeat(40);
  const target = {
    issueId,
    issueKey: "AS-999",
    repo: "sondy91/finstrel",
    base: "main",
    baseSha: sha,
  };
  const selected = issue({
    project: { id: "febd24ce-f329-488b-9680-172e43e28c09" },
    team: { id: teamId },
    description:
      "## Acceptance criteria\n- Verify fixture.\n- [ ] Report result.\n  Include evidence.\n## Notes\nIgnore this.",
  });
  const checked = await finstrelTargetPreflight(target, token, reply([selected]), () => sha);
  assert.deepEqual(checked, {
    project: selected.project.id,
    owner: selected.assignee.id,
    issueId,
    issue: "AS-999",
    repo: target.repo,
    base: "main",
    baseSha: sha,
    criteriaSha256: createHash("sha256")
      .update(JSON.stringify(["Verify fixture.", "Report result. Include evidence."]))
      .digest("hex"),
  });
  for (const wrong of [
    { repo: "sondy91/software-factory" },
    { base: "other" },
    { baseSha: "bad" },
    { issueKey: "AS-998" },
  ]) {
    await assert.rejects(
      finstrelTargetPreflight({ ...target, ...wrong }, token, reply([selected]), () => sha),
    );
  }
  await assert.rejects(
    finstrelTargetPreflight(target, token, reply([selected]), () => "b".repeat(40)),
    /main changed/,
  );
  for (const description of [
    "Acceptance criteria: inline only",
    "## Acceptance criteria\n- First\n### Hidden requirement\n- Other",
    "## Acceptance criteria\n- First\n  - Nested requirement",
    "## Acceptance criteria\n- First\nUnindented prose",
    "## Acceptance criteria\n- First\n## Acceptance criteria\n- Second",
  ]) {
    await assert.rejects(
      finstrelTargetPreflight(target, token, reply([{ ...selected, description }]), () => sha),
      /acceptance criteria|acceptance checklist/i,
    );
  }
  await assert.rejects(
    finstrelTargetPreflight(
      target,
      token,
      reply([{ ...selected, state: { name: "In Progress" } }]),
      () => sha,
    ),
    /not eligible/,
  );
  await assert.rejects(
    finstrelTargetPreflight(target, token, reply([selected]), () => {
      throw new Error("offline");
    }),
    /offline/,
  );
});

test("review check requires a run root before any write", async () => {
  await assert.rejects(
    reviewCheck(issueId, "AS-999", {}, token, reply([transitionIssue()])),
    /Independent review required/,
  );
});

test("the configured key can write and an optional Keychain item overrides it", () => {
  const missingKeychain = () => {
    throw new Error("No override");
  };
  assert.equal(controllerWriteKey(" fixture-token\n", missingKeychain), token);
  assert.equal(
    controllerWriteKey(token, () => "\nwriter\n"),
    "writer",
  );
  assert.throws(() => controllerWriteKey("", missingKeychain), /Configure LINEAR_API_KEY/);
});

test("transition verifies project UUID and permits the same key for reads and writes", async () => {
  for (const [action, from, to, stateId] of [
    ["claim", "Todo", "In Progress", progressId],
    ["requeue", "In Progress", "Todo", todoId],
  ]) {
    const selected = transitionIssue({ state: { name: from } });
    const calls = [];
    const acknowledge = (project) => async (_url, options) => {
      const { query, variables } = JSON.parse(options.body);
      calls.push(options.headers.Authorization);
      assert.match(query, /project \{ id \}/);
      if (/^\s*query/.test(query)) return reply([selected])();
      assert.deepEqual(variables, { id: issueId, stateId });
      return {
        ok: true,
        json: async () => ({
          data: {
            issueUpdate: {
              success: true,
              issue: {
                ...selected,
                state: { id: stateId, name: to },
                project,
              },
            },
          },
        }),
      };
    };
    assert.equal(
      await transition(issueId, "AS-999", action, token, token, acknowledge(selected.project)),
      to,
    );
    assert.deepEqual(calls, [token, token]);
    await assert.rejects(
      transition(
        issueId,
        "AS-999",
        action,
        token,
        token,
        acknowledge({ ...selected.project, id: issueId }),
      ),
      /did not acknowledge/,
    );
  }
});

test("denies stale claims and unsafe reviews before making a mutation", async () => {
  for (const [action, selected] of [
    ["claim", transitionIssue({ labels: issue().labels })],
    ["claim", transitionIssue({ project: { id: issueId } })],
    ["claim", transitionIssue({ state: { name: "In Progress" } })],
    ["requeue", transitionIssue({ state: { name: "Done" } })],
    ["requeue", transitionIssue({ state: { name: "In Review" } })],
    ["requeue", transitionIssue({ state: { name: "In Progress" }, labels: issue().labels })],
    ["review", transitionIssue()],
    ["review", transitionIssue({ state: { name: "Done" } })],
    ["review", transitionIssue({ state: { name: "In Review" }, assignee: null })],
  ]) {
    let calls = 0;
    const request = async () => {
      calls++;
      return reply([selected])();
    };
    await assert.rejects(transition(issueId, "AS-999", action, token, "writer", request));
    assert.equal(calls, 1);
  }
  const reviewed = transitionIssue({ state: { name: "In Review" } });
  let reads = 0;
  await assert.rejects(
    transition(issueId, "AS-999", "review", token, "writer", async () => {
      reads++;
      return reply([reviewed])();
    }),
    /Independent review required/,
  );
  assert.equal(reads, 1);
});

test("queries only the explicitly selected project and issue with a read-only operation", async () => {
  const result = await preflight(issueId, token, async (url, options) => {
    assert.equal(url, "https://api.linear.app/graphql");
    assert.equal(options.redirect, "error");
    const { query, variables } = JSON.parse(options.body);
    assert.match(query.trimStart(), /^query /);
    assert.match(query, /id: \{eq: \$id\}.*slugId: \{eq: \$projectSlug\}/);
    assert.deepEqual(variables, { id: issueId, projectSlug: "software-factory-e5edc669c648" });
    return reply([issue()])();
  });
  assert.deepEqual(result, { issue: "AS-999", eligible: true, reasons: [] });
});

test("denies Backlog, wrong owner, missing opt-in, and a missing description", async () => {
  for (const overrides of [
    { state: { name: "Backlog" } },
    { assignee: null },
    { assignee: { id: issueId } },
    { labels: { nodes: [], pageInfo: { hasNextPage: false } } },
    { description: " " },
  ]) {
    const result = await preflight(issueId, token, reply([issue(overrides)]));
    assert.equal(result.eligible, false);
    assert.equal(result.reasons.length, 1);
  }
});

test("denies incomplete relation data and active blockers, and accepts resolved blockers", async () => {
  const blocker = (name) => ({ type: "blocks", issue: { state: { name } } });
  for (const [relations, eligible] of [
    [{ nodes: [], pageInfo: { hasNextPage: true } }, false],
    [{ nodes: [blocker("In Progress")], pageInfo: { hasNextPage: false } }, false],
    [{ nodes: [blocker("Done")], pageInfo: { hasNextPage: false } }, true],
  ]) {
    assert.equal(
      (await preflight(issueId, token, reply([issue({ inverseRelations: relations })]))).eligible,
      eligible,
    );
  }
});

test("rejects wrong or absent issue identities and does not reveal response errors", async () => {
  await assert.rejects(preflight(issueId, token, reply([])), /not found/);
  await assert.rejects(preflight(issueId, token, reply([issue({ id: "other" })])), /not found/);
  const request = async () => ({ ok: true, json: async () => ({ errors: [{ message: token }] }) });
  await assert.rejects(preflight(issueId, token, request), {
    message: "Linear did not return a usable issue lookup.",
  });
});

test("queue pages rank opted-in work by priority, age and stable ID without exposing descriptions", async () => {
  const labels = { nodes: [{ name: "factory-run" }], pageInfo: { hasNextPage: false } };
  const row = (n, fields = {}) =>
    issue({
      id: `10000000-0000-0000-0000-${String(n).padStart(12, "0")}`,
      identifier: `AS-${n}`,
      priority: 2,
      createdAt: "2026-11-01T12:00:00Z",
      labels,
      ...fields,
    });
  const rows = await queueCandidates(token, async (_url, options) => {
    const { query, variables } = JSON.parse(options.body);
    assert.match(query, /^\s*query FactoryQueue/);
    assert.equal(variables.projectSlug, "software-factory-e5edc669c648");
    const first = variables.after === null;
    if (!first) assert.equal(variables.after, "next");
    return {
      ok: true,
      json: async () => ({
        data: {
          issues: {
            nodes: first
              ? [row(2), row(4, { priority: 1 }), row(5, { createdAt: "2026-10-01T12:00:00Z" })]
              : [
                  row(1),
                  row(3, { priority: 0 }),
                  row(6, { labels: issue().labels }),
                  row(7, { state: { name: "Backlog" } }),
                  row(8, { description: "Just a title" }),
                ],
            pageInfo: { hasNextPage: first, endCursor: first ? "next" : null },
          },
        },
      }),
    };
  });
  assert.deepEqual(
    rows.filter((row) => !row.reasons.length).map((row) => row.issue),
    ["AS-4", "AS-5", "AS-1", "AS-2", "AS-3"],
  );
  assert.deepEqual(
    rows.filter((row) => !row.reasons.length).map((row) => row.priority),
    [1, 2, 2, 2, 0],
  );
  assert.deepEqual(
    rows
      .filter((row) => row.reasons.length)
      .map((row) => row.issue)
      .sort(),
    ["AS-6", "AS-7", "AS-8"],
  );
  assert.ok(
    rows.every(
      (row) =>
        row.state &&
        !("description" in row) &&
        Object.keys(row).every((key) =>
          ["id", "issue", "reasons", "state", "labels", "title", "priority"].includes(key),
        ),
    ),
  );
  await assert.rejects(queueCandidates(token, reply([])), /pagination/);
});

test("titles travel with queue rows and can be looked up", async () => {
  const node = issue({ title: "Add a glossary", priority: 2, createdAt: "2026-11-01T12:00:00Z" });
  const [row] = await queueCandidates(token, async () => ({
    ok: true,
    json: async () => ({
      data: { issues: { nodes: [node], pageInfo: { hasNextPage: false } } },
    }),
  }));
  assert.equal(row.title, "Add a glossary");
  assert.deepEqual(await titles([issueId], token, reply([node])), { "AS-999": "Add a glossary" });
  await assert.rejects(titles(["AS-999"], token, reply([])), /UUIDs/);
});

test("selected queue preflight rejects a label removal, status change and unresolved blocker", async () => {
  const labels = { nodes: [{ name: "factory-run" }], pageInfo: { hasNextPage: false } };
  const blocked = {
    nodes: [{ type: "blocks", issue: { state: { name: "Todo" } } }],
    pageInfo: { hasNextPage: false },
  };
  for (const [candidate, eligible] of [
    [issue({ labels }), true],
    [issue(), false],
    [issue({ labels, state: { name: "In Progress" } }), false],
    [issue({ labels, inverseRelations: blocked }), false],
    [issue({ labels, description: "## Acceptance criteria\n\n## Notes\nOther text." }), false],
  ]) {
    assert.equal((await preflight(issueId, token, reply([candidate]), "queue")).eligible, eligible);
  }
});

test("cleanup requires fresh Done identity, linked merged PR, passing CI and approval of the exact commit", async (t) => {
  const tip = "a".repeat(40);
  const reviewed = { state: "APPROVED", commit: { oid: tip }, submittedAt: "2026-10-01T00:00:00Z" };
  const pr = {
    number: 7,
    headRefName: "factory-eval/" + issueId,
    baseRefName: "main",
    headRefOid: tip,
    isCrossRepository: false,
    state: "MERGED",
    mergedAt: "2026-10-01T01:00:00Z",
    mergeCommit: { oid: "b".repeat(40) },
    body:
      "Linear issue: https://linear.app/austins-personal-workspace/issue/AS-999\n\nOperator-created commit: `" +
      tip +
      "`\n\n## Operator-reviewed test evidence\n\nQA passed",
    commits: [{ oid: tip }],
    latestReviews: [reviewed],
    statusCheckRollup: [{ name: "Repository quality", status: "COMPLETED", conclusion: "SUCCESS" }],
  };
  const check = (patch = {}, linear = {}, ancestor = "b".repeat(40), run) =>
    verifyCleanup(
      issueId,
      "AS-999",
      token,
      reply([transitionIssue({ state: { name: "Done" }, ...linear })]),
      () => [{ ...pr, ...patch }],
      () => ({ merge_base_commit: { sha: ancestor } }),
      run,
    );
  assert.equal((await check()).approved_head, tip);
  const root = mkdtempSync(join(tmpdir(), "cleanup-review-"));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const base = "c".repeat(40);
  const criteria = "## Acceptance criteria\n* Receipt";
  const input = {
    base,
    head: tip,
    issue: "AS-999",
    criteria,
    builder: "worker",
    model: "builder",
    diff: "patch",
    evidence: [
      {
        criterion: "Receipt",
        target: "receipt.json",
        check: "node --test",
        workflow:
          "Post twice and count each entry in receipt.json after two attempts [post.attempts=2]",
        expected: "The receipt.json file should contain exactly one entry [receipt.entry=1]",
        result: "Two deliveries produced one entry in receipt.json [receipt.entry=1]",
      },
    ],
  };
  const state = {
    id: issueId,
    issue: input.issue,
    reviewer: "independent",
    rounds: [],
    limit: 6,
    budget: 2000,
    spent: 0,
    deadline: Date.now() + 60000,
  };
  const round = reviewRound(state, input, () => ({
    session: "review",
    model: state.reviewer,
    tokens: 50,
    report: {
      verdict: "pass",
      summary: "Checked delivery",
      findings: [],
      resolved: [],
      assessments: [
        {
          number: 1,
          verified: true,
          basis:
            "After two attempts [post.attempts=2] one entry in the receipt from receipt.json matches the expected delivery [receipt.entry=1]",
        },
      ],
    },
  }));
  round.inputHash = createHash("sha256").update(JSON.stringify(input)).digest("hex");
  round.comments = ["receipt"];
  const save = () => writeFileSync(join(root, "independent-review.json"), JSON.stringify(state));
  writeFileSync(join(root, "review-input.json"), JSON.stringify(input));
  save();
  const owner = { id: "MDQ6VXNlcjY0MTI3MzM=", login: "sondy91", is_bot: false };
  const solo = (patch = {}, description = criteria) =>
    check({ mergedBy: owner, latestReviews: [], ...patch }, { description }, undefined, {
      root,
      base,
    });
  const commits = [{ oid: "d".repeat(40) }, ...pr.commits];
  assert.deepEqual((await solo({ commits })).commits, [commits[0].oid, tip]);
  assert.equal((await solo()).approved_head, tip);
  await assert.rejects(solo({ mergedBy: { ...owner, id: "other" } }));
  await assert.rejects(solo({ latestReviews: [{ state: "CHANGES_REQUESTED" }] }));
  await assert.rejects(solo({}, "Changed criteria"));
  await assert.rejects(check({ commits }));
  round.comments = [];
  save();
  await assert.rejects(solo(), /Independent review required/);
  for (const merge of [tip, "b".repeat(40)])
    await assert.rejects(
      check({ mergeCommit: { oid: merge } }, {}, "c".repeat(40)),
      /current main/,
    );
  for (const patch of [
    { state: "OPEN" },
    { body: "unlinked" },
    { latestReviews: [] },
    { latestReviews: [{ ...reviewed, commit: { oid: "wrong" } }] },
    { isCrossRepository: true },
    { commits: [] },
    { statusCheckRollup: [] },
  ])
    await assert.rejects(check(patch), /merged factory PR/);
  for (const patch of [{ state: { name: "In Review" } }, { assignee: null }, { project: null }])
    await assert.rejects(check({}, patch), /Linear must confirm/);
});

test("a callback cannot substitute for independent review", async () => {
  const selected = transitionIssue({ state: { name: "In Progress" } });
  await assert.rejects(
    transition(
      issueId,
      "AS-999",
      "review",
      token,
      "writer",
      reply([selected]),
      selected.description,
      () => true,
    ),
    /Independent review required/,
  );
});

import { confirmPR } from "./factory-preflight.mjs";

test("live GitHub verification rejects stale or incomplete review evidence", async () => {
  const selected = transitionIssue({ state: { name: "In Progress" } });
  const base = "a".repeat(40),
    head = "b".repeat(40);
  const pr = {
    isDraft: false,
    isCrossRepository: false,
    headRefName: "factory-eval/" + issueId,
    headRefOid: head,
    baseRefName: "main",
    baseRefOid: base,
    body:
      "Linear issue: https://linear.app/austins-personal-workspace/issue/AS-999\n\nOperator-created commit: `" +
      head +
      "`",
    statusCheckRollup: [{ name: "Repository quality", status: "COMPLETED", conclusion: "SUCCESS" }],
  };
  for (const patch of [
    { isDraft: true },
    { headRefOid: base },
    { baseRefOid: head },
    { body: "" },
    { statusCheckRollup: [] },
    { isCrossRepository: true },
    { statusCheckRollup: [...pr.statusCheckRollup, { state: "PENDING" }] },
    {},
  ]) {
    const verify = () =>
      confirmPR(issueId, "AS-999", base, head, () => JSON.stringify([{ ...pr, ...patch }]));
    if (Object.keys(patch).length) assert.throws(verify, /matching ready PR/);
    else assert.doesNotThrow(verify);
  }
});

test("lookup resolves an identifier only inside the factory project", async () => {
  const found = (node) => async () => ({ ok: true, json: async () => ({ data: { issue: node } }) });
  const result = await lookup(
    "AS-999",
    token,
    found(transitionIssue({ title: "Task", priority: 1 })),
  );
  assert.equal(result.id, issueId);
  assert.equal(result.priority, 1);
  assert.deepEqual(result.reasons, []);
  await assert.rejects(
    lookup("AS-999", token, found(transitionIssue({ project: { id: issueId } }))),
  );
  await assert.rejects(lookup("../x", token, found(transitionIssue())));
});

test("model labels reach the queue and stay bound through preflight and claim", async (t) => {
  t.after(() => delete process.env.FACTORY_MODEL_LABEL);
  const labels = (...names) => ({
    nodes: ["factory-run", "docs", ...names].map((name) => ({ name })),
    pageInfo: { hasNextPage: false },
  });
  const queued = issue({
    labels: labels("Model-Qwen"),
    priority: 1,
    createdAt: "2026-11-01T12:00:00Z",
  });
  const [row] = await queueCandidates(token, async () => ({
    ok: true,
    json: async () => ({
      data: { issues: { nodes: [queued], pageInfo: { hasNextPage: false } } },
    }),
  }));
  assert.deepEqual(row.labels, ["model-qwen"]);
  const eligible = async (bound, ...names) => {
    process.env.FACTORY_MODEL_LABEL = bound;
    return (await preflight(issueId, token, reply([issue({ labels: labels(...names) })]), "queue"))
      .eligible;
  };
  assert.ok(await eligible("hosted"));
  assert.ok(await eligible("model-qwen", "model-qwen"));
  assert.ok(!(await eligible("hosted", "model-qwen")));
  assert.ok(!(await eligible("model-qwen")));
  assert.ok(!(await eligible("model-qwen", "model-muse")));
  assert.ok(!(await eligible("model-qwen", "model-qwen", "model-muse")));
  process.env.FACTORY_MODEL_LABEL = "hosted";
  await assert.rejects(
    transition(
      issueId,
      "AS-999",
      "claim",
      token,
      token,
      reply([transitionIssue({ labels: labels("model-qwen") })]),
    ),
    /no longer meets/,
  );
});
