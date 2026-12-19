import assert from "node:assert/strict";
import test from "node:test";
import { reviewRound, ready, deliver, decide } from "./review-loop.mjs";

const state = () => ({
  issue: "AS-103",
  reviewer: "independent",
  rounds: [],
  limit: 6,
  budget: 2000,
  spent: 0,
  deadline: Date.now() + 60000,
});
const input = {
  issue: "AS-103",
  head: "b".repeat(40),
  base: "a".repeat(40),
  criteria: "Test behavior",
  builder: "builder",
  model: "builderModel",
  diff: "patch",
  evidence: "tests passed",
};
const finding = (severity, id = "F1") => ({
  severity,
  id,
  location: "file",
  problem: "problem",
  fix: "fix",
  verify: "test",
});
const report = (findings = [], resolved = []) => ({
  verdict: "pass",
  summary: "Inspected diff",
  findings,
  resolved,
});
function turn(s, review, patch = {}) {
  const result = reviewRound(s, { ...input, ...patch }, () => ({
    model: s.reviewer,
    session: "review-" + s.rounds.length,
    tokens: 50,
    report: review,
  }));
  result.comments = [];
  return result;
}

test("low-only and clean pass once, blocking findings always require repair in severity order", () => {
  for (const findings of [[], [finding("low")]])
    assert.equal(turn(state(), report(findings)).decision, "pass");
  const mixed = report(
    ["low", "moderate", "critical", "high"].map((level, i) => finding(level, "F" + (i + 1))),
  );
  assert.equal(decide(mixed), "repair");
  assert.deepEqual(
    mixed.findings.map((f) => f.severity),
    ["critical", "high", "moderate", "low"],
  );
  assert.throws(() => decide(report(), [mixed]), /omitted/);
  assert.throws(() => decide(report([finding("low")]), [report([finding("high")])]), /downgrade/);
});

test("new findings in round two require another fix and an independent third review", async () => {
  const s = state();
  const events = [];
  const sync = () =>
    deliver(
      s,
      async (item) => {
        events.push(item);
        return item.id;
      },
      () => {},
    );
  assert.ok(!ready(s, input));
  assert.equal(turn(s, report([finding("critical")])).decision, "repair");
  await sync();
  assert.equal(
    turn(s, report([finding("moderate", "F2")], ["F1"]), {
      head: "c".repeat(40),
      answers: { F1: "fixed" },
    }).decision,
    "repair",
  );
  await sync();
  const last = { ...input, head: "d".repeat(40), answers: { F2: "tested" } };
  assert.equal(turn(s, report([], ["F2"]), last).decision, "pass");
  assert.ok(!ready(s, last));
  await sync();
  assert.ok(ready(s, last));
  for (const key of ["head", "base", "criteria", "issue"])
    assert.ok(!ready(s, { ...last, [key]: "changed" }));
  assert.equal(events.length, 5);
  assert.ok(events.slice(1).every((item) => item.parentId === events[0].id));
});

test("uncertain writes reconcile by receipt without a duplicate", async () => {
  const s = state();
  turn(s, report());
  let saved;
  await assert.rejects(
    deliver(
      s,
      async (item) => {
        saved = item;
        throw Error("network");
      },
      () => {},
    ),
  );
  assert.ok(!ready(s, input));
  await deliver(
    s,
    async (item, retry) => {
      assert.ok(retry);
      assert.deepEqual(item, saved);
      return saved.id;
    },
    () => {},
  );
  assert.ok(ready(s, input));
  await deliver(
    s,
    () => assert.fail(),
    () => {},
  );
});

test("stall, missing evidence, identity, credential and cost limits fail closed", () => {
  const s = state();
  s.limit = 1;
  assert.equal(turn(s, report([finding("high")])).decision, "hold");
  assert.throws(() => turn(s, report()), /paused/);
  const budget = state();
  budget.budget = 10;
  assert.equal(turn(budget, report()).decision, "hold");
  assert.throws(() => turn(state(), report(), { evidence: "" }));
  assert.throws(() => turn(state(), report(), { builder: "review-0" }));
  assert.throws(() => turn(state(), { ...report(), summary: "Bearer example" }));
  assert.throws(() => turn({ ...state(), deadline: 0 }, report()));
});

import { reviewComment } from "./review-comments.mjs";
test("Linear reconciles an interrupted threaded reply against the issue and exact parent", async () => {
  const s = { issue: "AS-103", id: "issue" };
  const item = { id: "reply", body: "review", parentId: "first" };
  const issue = {
    id: s.id,
    identifier: s.issue,
    project: { id: "eb5a33c5-cf4e-4c51-8c61-fe60d117b537" },
    team: { id: "55b59153-cdcb-427a-aed2-52a5e1c475bb" },
    assignee: { id: "5d1cde63-c19f-4de7-b168-031ea547bee4" },
    state: { name: "In Progress" },
    inverseRelations: { nodes: [], pageInfo: { hasNextPage: false } },
  };
  const comment = { ...item, issue, parent: { id: item.parentId } };
  let writes = 0;
  const request = async (_, opts) => {
    const { query } = JSON.parse(opts.body);
    if (query.startsWith("mutation")) writes++;
    return Response.json({ data: { issue, comment, commentCreate: { success: true, comment } } });
  };
  for (const retry of [false, true])
    assert.equal(await reviewComment(s, item, retry, request, "test"), item.id);
  comment.parent.id = "other";
  await assert.rejects(reviewComment(s, item, true, request, "test"), /Uncertain/);
  issue.inverseRelations.pageInfo.hasNextPage = true;
  await assert.rejects(reviewComment(s, item, false, request, "test"), /changed/);
  assert.equal(writes, 1);
});
