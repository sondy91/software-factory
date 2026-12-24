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
  criteria: "## Acceptance criteria\n* Receipt",
  builder: "builder",
  model: "builderModel",
  diff: "patch",
  evidence: [
    {
      criterion: "Receipt",
      target: "receipt.json",
      expected: "The receipt.json file should contain exactly one entry [receipt.entry=1]",
      check: "node --test",
      workflow:
        "Post twice and count each entry in receipt.json after two attempts [post.attempts=2]",
      result: "Two deliveries produced one entry in receipt.json [receipt.entry=1]",
    },
  ],
};
const answer = (response, dispute = false) => ({
  response: response + " to prevent receipt.id changes in receipt.json",
  target: "receipt.json",
  expected: "The receipt.json file must preserve the original ID abc123 [receipt.id=abc123]",
  dispute,
  check: "node --test",
  result: "Retry kept the original ID abc123 in receipt.json [receipt.id=abc123]",
});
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
  assessments: [
    {
      number: 1,
      verified: true,
      basis:
        "After two attempts [post.attempts=2] one entry in the receipt from receipt.json matches the one expected delivery [receipt.entry=1]",
    },
  ],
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
      answers: { F1: answer("Fixed regression — unit case passed") },
    }).decision,
    "repair",
  );
  await sync();
  const last = {
    ...input,
    head: "d".repeat(40),
    answers: { F2: answer("Adjusted check — fixture now passes") },
  };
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

test("transient reviewer failures do not consume the round limit", () => {
  const s = state();
  s.limit = 1;
  // Report-less failure holds (timeout, provider error) are not reviews.
  s.rounds = Array.from({ length: 5 }, (_, i) => ({
    number: i + 1,
    decision: "hold",
    head: input.head,
    base: input.base,
  }));
  assert.equal(turn(s, report([finding("high")])).decision, "hold");
});

test("five reported rounds on the same head stall until a repair commit", () => {
  const s = state();
  s.rounds = Array.from({ length: 5 }, (_, i) => ({
    number: i + 1,
    decision: "hold",
    head: input.head,
    base: input.base,
    report: report([finding("high")]),
  }));
  assert.throws(
    () => turn(s, report(), { answers: { F1: answer("Fixed the duplicate write guard") } }),
    /Stalled\. Commit a repair/,
  );
  // A new head resets the stall.
  const fresh = state();
  fresh.rounds = structuredClone(s.rounds);
  assert.equal(
    turn(fresh, report([], ["F1"]), {
      head: "c".repeat(40),
      answers: { F1: answer("Fixed the duplicate write guard") },
    }).decision,
    "pass",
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
  assert.throws(() => turn(state(), { ...report(), summary: "Bearer " + "example" }));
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

test("unchanged dispute requires fresh evidence and cannot repeat", () => {
  const s = state();
  const feedback = report([finding("moderate"), finding("low", "F2")]);
  turn(s, feedback);
  const answers = {
    F1: answer("Reproduced behavior in receipt.json", true),
    F2: answer("Optional follow-up — no impact on check"),
  };
  assert.throws(() => turn(s, feedback, { answers }), /new evidence/);
  turn(s, feedback, {
    answers,
    evidence: [
      {
        criterion: "Receipt",
        target: "receipt.json",
        expected: "The receipt.json file should contain exactly one entry [receipt.entry=1]",
        check: "fixture repeat behavior",
        workflow:
          "Replay receipt.json with a fresh request and count each entry after two attempts [post.attempts=2]",
        result: "Three retries preserved one entry in receipt.json [receipt.entry=1]",
      },
    ],
  });
  assert.throws(() => turn(s, feedback, { answers }), /Repeated disagreement/);
  assert.throws(() => turn(state(), report(), { evidence: "tests pass" }));
});

import { main, requirePass } from "./review-loop.mjs";
import { execFileSync, spawn } from "node:child_process";
import {
  existsSync,
  rmdirSync,
  mkdirSync,
  mkdtempSync,
  writeFileSync,
  rmSync,
  readFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

test("controller reloads the review ledger and reconciles replies across CLI invocations", async (t) => {
  const root = mkdtempSync(join(tmpdir(), "review-fixture-"));
  const old = { ...process.env };
  t.after(() => {
    process.env.PATH = old.PATH;
    if (old.CODEX_HOME === undefined) delete process.env.CODEX_HOME;
    else process.env.CODEX_HOME = old.CODEX_HOME;
    rmSync(root, { recursive: true, force: true });
  });
  const workspace = join(root, "work");
  const id = "7e444266-4adc-4eac-a0ba-2f8455d6e683",
    issue = input.issue;
  const git = (...args) =>
    execFileSync(
      "git",
      [
        "-c",
        "user.name=Fixture",
        "-c",
        "user.email=test@example.invalid",
        "-c",
        "core.hooksPath=/dev/null",
        ...args,
      ],
      { cwd: root, encoding: "utf8", env: { PATH: old.PATH, GIT_CONFIG_GLOBAL: "/dev/null" } },
    ).trim();
  git("init", "-q", "-b", "factory-eval/" + id, workspace);
  const commit = (i) => {
    writeFileSync(join(workspace, "file"), String(i));
    git("-C", workspace, "add", "file");
    git("-C", workspace, "commit", "-qm", "fixture");
    return git("-C", workspace, "rev-parse", "HEAD");
  };
  const base = commit(0);
  const write = (name, value) => writeFileSync(join(root, name), JSON.stringify(value));
  write("run.json", {
    workspace,
    issue_id: id,
    issue_key: issue,
    repo: "sondy91/software-factory",
    base: "main",
    base_sha: base,
  });
  process.env.PATH = root + ":" + old.PATH;
  process.env.CODEX_HOME = root;
  writeFileSync(
    join(root, "codex"),
    `#!/usr/bin/env node
const fs=require("node:fs");
const args=process.argv;
if(!args.includes("read-only")||!args.includes("shell_tool"))process.exit(1);
const result=JSON.parse(fs.readFileSync(process.env.CODEX_HOME+"/response"));
const packet=JSON.parse(fs.readFileSync(0,"utf8").split("\\n").slice(1).join("\\n"));
fs.writeFileSync(process.env.CODEX_HOME+"/snapshot",packet.diff);
fs.writeFileSync(process.env.CODEX_HOME+"/scope.json", JSON.stringify(packet));
fs.writeFileSync(args[args.indexOf("--output-last-message")+1],JSON.stringify(result));
console.log(JSON.stringify({type:"thread.started",thread_id:require("node:crypto").randomUUID()}));
const injected=process.env.CODEX_HOME+"/injected";
const failure=fs.existsSync(injected)&&JSON.parse(fs.readFileSync(injected));
if(!failure?.missingStart)console.log(JSON.stringify({type:"turn.started"}));
if(failure?.before)console.log(JSON.stringify({type:failure.type}));
console.log(JSON.stringify({type:"turn.completed",usage:{input_tokens:20,output_tokens:10}}));
if(failure&&!failure.before&&failure.type)console.log(JSON.stringify({type:failure.type}));
if(failure?.stall)setTimeout(()=>{},12000);
if(failure?.second){
 console.log(JSON.stringify({type:"turn.started"}));
 console.log(JSON.stringify({type:"turn.completed",usage:{input_tokens:19,output_tokens:13}}));
}
`,
    { mode: 0o700 },
  );
  write("prs", []);
  writeFileSync(join(root, "main-sha"), base);
  const ghReview = `#!/bin/sh
if [ "$1" = api ]; then cat "$(dirname "$0")/main-sha"; else cat "$(dirname "$0")/prs"; fi
`;
  writeFileSync(join(root, "gh"), ghReview, { mode: 0o700 });
  const clean = join(root, "clean");
  mkdirSync(clean);
  const first = commit("9  \n");
  write("clean/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  write("clean/review-input.json", { ...input, base, head: first });
  write("response", report());
  const cleanPreview = JSON.parse(
    execFileSync(process.execPath, ["scripts/review-loop.mjs", "run", clean], { encoding: "utf8" }),
  );
  assert.equal(cleanPreview.decision, "pass");
  assert.ok(readFileSync(join(root, "snapshot"), "utf8").endsWith("+9  \n"));
  // Launch the actual CLI with private fake transports and no access to Keychain.
  const fixture = join(root, "linear.mjs");
  writeFileSync(
    fixture,
    `
import fs from "node:fs";
import cp from "node:child_process";
import {syncBuiltinESMExports} from "node:module";
const exec=cp.execFileSync;
cp.execFileSync=(file,...args)=>file==="/usr/bin/security"?"fixture":exec(file,...args);
syncBuiltinESMExports();
const root=process.env.CODEX_HOME;
const selected={id:${JSON.stringify(id)},identifier:"AS-103",description:fs.existsSync(root+"/changed-description")?"changed":${JSON.stringify(input.criteria)}+(fs.existsSync(root+"/revised-description")?" and entry":""),project:{id:"eb5a33c5-cf4e-4c51-8c61-fe60d117b537"},team:{id:"55b59153-cdcb-427a-aed2-52a5e1c475bb",states:{nodes:[{name:"In Review",id:"66666666-6666-6666-6666-666666666666"}],pageInfo:{hasNextPage:false}}},assignee:{id:"5d1cde63-c19f-4de7-b168-031ea547bee4"},state:{name:fs.existsSync(root+"/writes")?"In Review":"In Progress"},inverseRelations:{nodes:[],pageInfo:{hasNextPage:false}}};
globalThis.fetch=async(_,opts)=>{
 const {query,variables}=JSON.parse(opts.body);
 if(query.includes("ReviewReceipt"))return Response.json({data:{comment:JSON.parse(fs.readFileSync(root+"/"+variables.id))}});
 if(query.includes("commentCreate")){
  fs.appendFileSync(root+"/creates",variables.input.id+"\\n");
  const comment={...variables.input,issue:selected,parent:variables.input.parentId?{id:variables.input.parentId}:null};
  fs.writeFileSync(root+"/"+comment.id,JSON.stringify(comment),{flag:"wx"});
  if(fs.existsSync(root+"/interrupt")){fs.unlinkSync(root+"/interrupt");throw Error("lost acknowledgement")}
  return Response.json({data:{commentCreate:{success:true,comment}}});
 }
 if(query.includes("ReviewIssue") && fs.existsSync(root+"/offline"))throw Error("fixture offline");
 if(query.includes("ReviewIssue"))return Response.json({data:{issue:selected}});
 if(query.includes("issueUpdate")){
  fs.appendFileSync(root+"/writes","x");
  return Response.json({data:{issueUpdate:{success:true,issue:{...selected,state:{name:"In Review",id:variables.stateId}}}}});
 }
 return Response.json({data:{issues:{nodes:[selected]}}});
};
`,
  );
  const cli = (...args) =>
    execFileSync(process.execPath, ["--import", fixture, ...args], {
      encoding: "utf8",
      stdio: "pipe",
    });
  const creates = () => readFileSync(join(root, "creates"), "utf8").trim().split("\n");
  const moved = join(root, "moved-base");
  mkdirSync(moved);
  for (const file of ["run.json", "independent-review.json", "review-input.json"])
    write("moved-base/" + file, JSON.parse(readFileSync(join(clean, file))));
  writeFileSync(join(root, "main-sha"), first);
  assert.throws(
    () => cli("scripts/review-loop.mjs", "post", moved, cleanPreview.approval),
    /Preview the hold/,
  );
  const changedBase = JSON.parse(cli("scripts/review-loop.mjs", "show", moved));
  assert.match(changedBase.comments[0], /Remote main changed/);
  assert.ok(!existsSync(join(root, "creates")));
  writeFileSync(join(root, "main-sha"), base);
  const changedDir = join(root, "changed-before-post");
  mkdirSync(changedDir);
  for (const file of ["run.json", "independent-review.json", "review-input.json"])
    write("changed-before-post/" + file, JSON.parse(readFileSync(join(clean, file))));
  write("changed-description", true);
  assert.throws(
    () => cli("scripts/review-loop.mjs", "post", changedDir, cleanPreview.approval),
    /Preview the hold/,
  );
  const changedPreview = JSON.parse(cli("scripts/review-loop.mjs", "show", changedDir));
  assert.equal(changedPreview.decision, "hold");
  assert.match(changedPreview.comments[0], /Linear acceptance criteria changed/);
  assert.ok(!existsSync(join(root, "creates")));
  rmSync(join(root, "changed-description"));
  write("offline", true);
  assert.throws(
    () => cli("scripts/review-loop.mjs", "post", clean, cleanPreview.approval),
    /Linear request failed/,
  );
  assert.ok(!JSON.parse(readFileSync(join(clean, "independent-review.json"))).pending);
  rmSync(join(root, "offline"));
  write("interrupt", true);
  assert.throws(
    () => cli("scripts/review-loop.mjs", "post", clean, cleanPreview.approval),
    /Linear request failed/,
  );
  const pending = JSON.parse(readFileSync(join(clean, "independent-review.json"))).pending;
  cli("scripts/review-loop.mjs", "post", clean, cleanPreview.approval);
  assert.deepEqual(creates(), [pending.id]);
  assert.equal(requirePass(clean, id, issue, base, first), input.criteria);
  const sync = () =>
    cli("scripts/factory-preflight.mjs", "--review", id, issue, clean, base, first);
  writeFileSync(join(root, "gh"), ghReview);
  const pr = {
    isCrossRepository: false,
    headRefName: "factory-eval/" + id,
    headRefOid: first,
    baseRefName: "main",
    baseRefOid: base,
    body:
      "Linear issue: https://linear.app/austins-personal-workspace/issue/AS-103\n\nOperator-created commit: `" +
      first +
      "`",
    statusCheckRollup: [{ name: "Repository quality", status: "COMPLETED", conclusion: "SUCCESS" }],
  };
  write("prs", [{ ...pr, isDraft: true }]);
  assert.throws(sync, /matching ready PR/);
  write("prs", [{ ...pr, isDraft: false }]);
  // Exercise the coordinator with the same persisted pass and controlled transports.
  const coordinator = join(root, "coordinator");
  mkdirSync(coordinator);
  for (const name of ["review-input.json", "independent-review.json"])
    write("coordinator/" + name, JSON.parse(readFileSync(join(clean, name))));
  write("coordinator/run.json", {
    ...JSON.parse(readFileSync(join(clean, "run.json"))),
    issue_url: "fixture",
    scratch: join(coordinator, "scratch"),
    work: join(coordinator, "work"),
    workspace: join(coordinator, "work", issue),
  });
  const ghScript = readFileSync(join(root, "gh"), "utf8");
  const url = "https://github.com/sondy91/software-factory/pull/1";
  writeFileSync(
    join(root, "gh"),
    `#!/bin/sh
case "$*" in
  *"--jq .body"*) echo fixture;;
  *"--jq"*) printf '%s\\tfalse\\tmain\\t%s\\tsondy91\\tsoftware-factory\\tfixture\\n' '${url}' '${first}';;
  *"pr view"*) cat "$(dirname "$0")/view";;
  *) cat "$(dirname "$0")/prs";;
esac
`,
  );
  const invoke = (candidate = first) =>
    execFileSync(
      "elixir",
      [
        "-r",
        "scripts/factory_run.exs",
        "-e",
        `
  FactoryRun.sync_review!(hd(System.argv()),%{repo: "sondy91/software-factory",base: "main",branch: "factory-eval/${id}",commit: "${candidate}",base_sha: "${base}",body: "fixture",title: "fixture"})
  `,
        "--",
        coordinator,
      ],
      {
        encoding: "utf8",
        env: { ...process.env, FACTORY_RUN_TEST: "1", NODE_OPTIONS: "--import=" + fixture },
        stdio: "pipe",
      },
    );
  write("view", { ...pr, isDraft: true });
  assert.match(invoke(), /pending promotion approval or passing CI/);
  write("view", {
    ...pr,
    isDraft: false,
    statusCheckRollup: [{ name: "Repository quality", status: "COMPLETED", conclusion: "FAILURE" }],
  });
  assert.match(invoke(), /pending promotion approval or passing CI/);
  for (const patch of [{ baseRefOid: first }, { headRefOid: base }]) {
    write("view", { ...pr, isDraft: false, ...patch });
    assert.throws(invoke, /PR (base|head) changed/);
  }
  write("view", { ...pr, isDraft: false });
  const approved = JSON.parse(readFileSync(join(coordinator, "independent-review.json")));
  write("coordinator/independent-review.json", { ...approved, pending });
  assert.throws(invoke, /Independent review required/);
  assert.ok(!existsSync(join(root, "writes")));
  for (const change of [
    { decision: "repair" },
    { decision: "hold" },
    { head: base },
    { comments: [] },
  ]) {
    const denied = structuredClone(approved);
    Object.assign(denied.rounds[0], change);
    write("coordinator/independent-review.json", denied);
    assert.throws(invoke, /Independent review required/);
  }
  write("coordinator/independent-review.json", approved);
  assert.match(invoke(), /Linear In Review/);
  assert.match(invoke(), /Linear In Review/);
  write("changed-description", true);
  assert.throws(invoke, /criteria changed/);
  rmSync(join(root, "changed-description"));
  write("coordinator/independent-review.json", { ...approved, stopped: true });
  assert.throws(invoke, /Independent review required/);
  write("coordinator/independent-review.json", approved);
  write("prs", [{ ...pr, isDraft: true }]);
  assert.throws(invoke, /matching ready PR/);
  write("prs", [{ ...pr, isDraft: false }]);
  assert.match(invoke(), /Linear In Review/);
  const coordinatorScript = readFileSync(join(root, "gh"), "utf8");
  function denyActual(dir) {
    const candidate = JSON.parse(readFileSync(join(dir, "review-input.json")));
    const sha = candidate.head;
    write(
      "coordinator/independent-review.json",
      JSON.parse(readFileSync(join(dir, "independent-review.json"))),
    );
    write("coordinator/review-input.json", candidate);
    const remote = { ...pr, headRefOid: sha, body: pr.body.replace(first, sha), isDraft: false };
    write("prs", [remote]);
    write("view", remote);
    writeFileSync(join(root, "gh"), coordinatorScript.replace(first, sha));
    assert.throws(() => invoke(sha), /Independent review required/);
    assert.ok(!existsSync(join(root, "writes")));
    writeFileSync(join(root, "gh"), ghScript);
    write("prs", []);
  }
  writeFileSync(join(root, "gh"), ghScript);

  assert.equal(readFileSync(join(root, "writes"), "utf8"), "x");
  rmSync(join(root, "writes"));
  write("prs", []);
  const revised = join(root, "revised-criteria");
  mkdirSync(revised);
  const revisedCriteria = input.criteria + " and entry";
  write("revised-criteria/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  write("revised-criteria/independent-review.json", approved);
  write("revised-criteria/review-input.json", {
    ...input,
    base,
    head: first,
    criteria: revisedCriteria,
    evidence: [{ ...input.evidence[0], criterion: "Receipt and entry" }],
  });
  assert.throws(() => requirePass(revised, id, issue, base, first));
  write("response", report());
  const rechecked = JSON.parse(cli("scripts/review-loop.mjs", "run", revised));
  assert.equal(rechecked.decision, "pass");
  assert.throws(() => requirePass(revised, id, issue, base, first));
  write("revised-description", true);
  cli("scripts/review-loop.mjs", "post", revised, rechecked.approval);
  rmSync(join(root, "revised-description"));
  assert.equal(requirePass(revised, id, issue, base, first), revisedCriteria);
  const sensitive = "password=" + "private-sentinel";
  for (const [source, patch, summary] of [
    ["builder identity", { builder: sensitive }],
    ["builder model", { model: sensitive }],
    ["reviewer text", {}, "DATABASE_PASSWORD=" + "private-sentinel"],
  ]) {
    const dir = join(root, source);
    mkdirSync(dir);
    write(source + "/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
    write(source + "/review-input.json", { ...input, base, head: first, ...patch });
    write("response", { ...report(), summary: summary ?? "valid summary" });
    const before = creates().length;
    const preview = JSON.parse(cli("scripts/review-loop.mjs", "run", dir));
    assert.equal(preview.decision, "hold");
    const expected = "Unsafe or missing " + source + " Open findings — none";
    const load = () => JSON.parse(readFileSync(join(dir, "independent-review.json")));
    assert.equal(load().rounds[0].intervention, expected);
    assert.ok(load().stopped);
    cli("scripts/review-loop.mjs", "post", dir, preview.approval);
    assert.equal(creates().length, before + 1);
    const rendered = JSON.parse(readFileSync(join(root, creates().at(-1)))).body;
    assert.equal(
      rendered,
      "**Controller · Round 1 · " + first.slice(0, 12) + " · hold**\n\n" + expected,
    );
    assert.throws(() => requirePass(dir, id, issue, base, first));
  }
  const evidenceOnly = join(root, "evidence-only");
  mkdirSync(evidenceOnly);
  write("evidence-only/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  const original = { ...input, base, head: first };
  write("evidence-only/review-input.json", original);
  const unverified = report();
  unverified.assessments[0].verified = false;
  write("response", unverified);
  const evidenceStep = (mode, approval) =>
    JSON.parse(cli("scripts/review-loop.mjs", mode, evidenceOnly, ...(approval ? [approval] : [])));
  const pausedEvidence = evidenceStep("run");
  assert.equal(pausedEvidence.decision, "hold");
  evidenceStep("post", pausedEvidence.approval);
  evidenceStep("continue", evidenceStep("show").continuation);
  const renewed = JSON.parse(readFileSync(join(evidenceOnly, "independent-review.json")));
  assert.throws(() => turn(renewed, report(), original), /Already reviewed/);
  write("evidence-only/review-input.json", {
    ...original,
    evidence: [
      {
        ...input.evidence[0],
        workflow:
          "Crash and retry the write then inspect each entry in receipt.json after two attempts [post.attempts=2]",
        result: "The interrupted write retained one entry in receipt.json [receipt.entry=1]",
      },
    ],
  });
  write("response", report());
  const accepted = evidenceStep("run");
  assert.equal(accepted.decision, "pass");
  evidenceStep("post", accepted.approval);
  assert.equal(requirePass(evidenceOnly, id, issue, base, first), input.criteria);
  const disputedDir = join(root, "disputed");
  mkdirSync(disputedDir);
  write("disputed/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  const disputeStep = (mode, approval) =>
    JSON.parse(cli("scripts/review-loop.mjs", mode, disputedDir, ...(approval ? [approval] : [])));
  const disputeInput = (action, answers = {}) => {
    write("disputed/review-input.json", {
      ...original,
      answers,
      evidence: [
        {
          ...input.evidence[0],
          workflow:
            action + " and inspect each receipt.json entry after two attempts [post.attempts=2]",
        },
      ],
    });
  };
  const objections = { F1: answer("Reproduced a concurrent retry", true) };
  disputeInput("Post twice");
  write("response", report([finding("high")]));
  const submit = () => {
    const preview = disputeStep("run");
    disputeStep("post", preview.approval);
    return preview;
  };
  assert.equal(submit().decision, "repair");
  disputeInput("Replay the original request", objections);
  assert.equal(submit().decision, "repair");
  disputeInput("Retry after a crash", {
    F1: answer("Reproduced an interrupted acknowledgement", true),
  });
  const disputed = submit();
  assert.equal(disputed.decision, "hold");
  assert.match(disputed.comments[0], /Adjudicate — F1/);
  const latestDispute = JSON.parse(readFileSync(join(root, creates().at(-1)))).body;
  assert.match(
    latestDispute,
    /No independent disposition.*F1 disputed.*Reproduced an interrupted acknowledgement.*node --test.*abc123/s,
  );
  assert.equal(latestDispute.split("Reproduced an interrupted acknowledgement").length, 2);
  disputeStep("continue", disputeStep("show").continuation);
  const loadDispute = () => JSON.parse(readFileSync(join(disputedDir, "independent-review.json")));
  assert.deepEqual(loadDispute().continuations[0].adjudicated, ["F1"]);
  const disputedInput = JSON.parse(readFileSync(join(disputedDir, "review-input.json")));
  assert.equal(turn(loadDispute(), report([], ["F1"]), disputedInput).decision, "pass");
  assert.equal(submit().decision, "repair");
  disputeInput("Restart before acknowledgement", objections);
  assert.match(submit().comments[0], /Repeated disagreement/);
  const stopped = join(root, "stopped");
  mkdirSync(stopped);
  write("stopped/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  write("stopped/review-input.json", { ...input, base, head: first });
  for (const scenario of ["duplicate", "remote-head"]) {
    const dir = join(root, scenario);
    mkdirSync(dir);
    write(scenario + "/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
    write(scenario + "/review-input.json", original);
    write("prs", [{ ...pr, isDraft: true, headRefOid: scenario === "remote-head" ? base : first }]);
    write(
      "response",
      report([finding("high"), { ...finding("high"), problem: "Different blocker" }]),
    );
    const cmd = (mode, key) =>
      JSON.parse(cli("scripts/review-loop.mjs", mode, dir, ...(key ? [key] : [])));
    const failed = cmd("run");
    assert.equal(failed.decision, "hold");
    assert.match(
      failed.comments[0],
      scenario === "remote-head" ? /Remote draft head changed/ : /duplicate finding ID/,
    );
    cmd("post", failed.approval);
    const recorded = JSON.parse(readFileSync(join(dir, "independent-review.json")));
    if (scenario === "duplicate") {
      const continuation = cmd("show").continuation;
      assert.equal(typeof continuation, "string");
      cmd("continue", continuation);
      const reconciled = JSON.parse(readFileSync(join(dir, "independent-review.json")));
      assert.equal(reconciled.manualReconciliation, false);
      assert.equal(reconciled.stopped, false);
      assert.equal(
        turn(reconciled, report([], ["F1"]), {
          head: "c".repeat(40),
          answers: { F1: answer("Fixed the duplicate write guard") },
        }).decision,
        "pass",
      );
    } else assert.equal(recorded.rounds[0].session, null);
    assert.throws(() => requirePass(dir, id, issue, base, first));
    write("prs", []);
  }
  for (const type of ["error", "turn.failed"])
    for (const before of [false, true]) {
      const scenario = type + before;
      const dir = join(root, scenario);
      mkdirSync(dir);
      write(scenario + "/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
      write(scenario + "/review-input.json", original);
      write("response", report());
      write("injected", { type, before });
      const uncertain = JSON.parse(cli("scripts/review-loop.mjs", "run", dir));
      rmSync(join(root, "injected"));
      assert.equal(uncertain.decision, "hold");
      assert.match(uncertain.comments[0], /Review failed/);
      assert.equal(JSON.parse(readFileSync(join(dir, "independent-review.json"))).spent, 30);
      assert.throws(() => requirePass(dir, id, issue, base, first));
    }
  for (const [n, failure] of [
    { missingStart: true },
    { missingStart: true, type: "turn.started" },
    { type: "turn.started" },
    { type: "turn.started", stall: true },
    { type: "item.completed" },
  ].entries()) {
    const scenario = "order" + n;
    const dir = join(root, scenario);
    mkdirSync(dir);
    write(scenario + "/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
    write(scenario + "/review-input.json", original);
    write("response", report());
    if (failure.stall)
      write(scenario + "/independent-review.json", {
        ...state(),
        issue,
        id,
        run: "stall",
        reviewer: "gpt-6.3-astra",
        deadline: Date.now() + 1700,
      });
    write("injected", failure);
    const uncertain = JSON.parse(cli("scripts/review-loop.mjs", "run", dir));
    rmSync(join(root, "injected"));
    assert.equal(uncertain.decision, "hold");
    assert.equal(JSON.parse(readFileSync(join(dir, "independent-review.json"))).spent, 30);
    assert.throws(() => requirePass(dir, id, issue, base, first));
    if (failure.type === "turn.started" && !failure.missingStart) {
      cli("scripts/review-loop.mjs", "post", dir, uncertain.approval);
      const show = JSON.parse(cli("scripts/review-loop.mjs", "show", dir));
      cli("scripts/review-loop.mjs", "continue", dir, show.continuation);
      const recovered = JSON.parse(readFileSync(join(dir, "independent-review.json")));
      assert.deepEqual(recovered.continuations[0].unknownUsage, [recovered.rounds[0].attempt]);
      assert.equal(recovered.spent, 30);
    }
  }
  const multiple = join(root, "two-turns");
  mkdirSync(multiple);
  write("two-turns/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  write("two-turns/review-input.json", original);
  write("response", report());
  write("injected", { second: true });
  const multiStep = (mode, key) =>
    JSON.parse(cli("scripts/review-loop.mjs", mode, multiple, ...(key ? [key] : [])));
  const multi = multiStep("run");
  rmSync(join(root, "injected"));
  assert.equal(multi.decision, "hold");
  multiStep("post", multi.approval);
  multiStep("continue", multiStep("show").continuation);
  const multiLedger = JSON.parse(readFileSync(join(multiple, "independent-review.json")));
  assert.equal(multiLedger.spent, 30);
  assert.deepEqual(multiLedger.continuations[0].unknownUsage, [multiLedger.rounds[0].attempt]);
  const broken = join(root, "broken-collection");
  mkdirSync(broken);
  write("broken-collection/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  write("broken-collection/review-input.json", original);
  write("response", { ...report(), findings: finding("high") });
  const brokenStep = (mode, key) =>
    JSON.parse(cli("scripts/review-loop.mjs", mode, broken, ...(key ? [key] : [])));
  const rejected = brokenStep("run");
  assert.equal(rejected.decision, "hold");
  assert.match(rejected.comments[0], /Manual reconciliation.*HIGH F1/s);
  brokenStep("post", rejected.approval);
  const brokenContinuation = brokenStep("show").continuation;
  assert.equal(typeof brokenContinuation, "string");
  brokenStep("continue", brokenContinuation);
  const reconciled = JSON.parse(readFileSync(join(broken, "independent-review.json")));
  assert.equal(reconciled.manualReconciliation, false);
  assert.equal(reconciled.stopped, false);
  const negativeName = join(root, "negative-name");
  mkdirSync(negativeName);
  write("negative-name/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  const rename = (value) =>
    JSON.parse(
      JSON.stringify(value)
        .replaceAll("receipt.json", "failed.test")
        .replaceAll("receipt.entry", "failed.entry")
        .replaceAll("in failed.test", "in the receipt failed.test"),
    );
  write("negative-name/review-input.json", rename(original));
  write("response", rename(report([{ ...finding("moderate"), impact: "maintainability" }])));
  const named = JSON.parse(cli("scripts/review-loop.mjs", "run", negativeName));
  assert.equal(named.decision, "pass");
  assert.match(named.comments[0], /Advisory · MODERATE F1 .maintainability/);
  cli("scripts/review-loop.mjs", "post", negativeName, named.approval);
  assert.equal(requirePass(negativeName, id, issue, base, first), input.criteria);
  const malformedDir = join(root, "malformed");
  mkdirSync(malformedDir);
  write("malformed/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
  write("malformed/review-input.json", original);
  write(
    "response",
    report([
      finding("low", "F2"),
      { ...finding("high", "F1"), verify: "assistant" + ": private-sentinel" },
    ]),
  );
  const malformedStep = (mode, key) =>
    JSON.parse(cli("scripts/review-loop.mjs", mode, malformedDir, ...(key ? [key] : [])));
  const unsafe = malformedStep("run");
  assert.equal(unsafe.decision, "hold");
  assert.doesNotMatch(unsafe.comments[0], /private-sentinel/);
  malformedStep("post", unsafe.approval);
  malformedStep("continue", malformedStep("show").continuation);
  const preserved = JSON.parse(readFileSync(join(malformedDir, "independent-review.json")));
  // The unsafe F1 is withheld, not persisted as an unresolvable placeholder:
  // the next review re-derives it and needs no answer for it.
  assert.deepEqual(preserved.rounds.at(-1).withheld, ["F1"]);
  assert.ok(!preserved.rounds.at(-1).report.findings.some((f) => f.id === "F1"));
  const recheck = turn(preserved, report([], ["F2"]), {
    ...original,
    head: "e".repeat(40),
  });
  assert.equal(recheck.decision, "pass");
  const initialState = {
    ...state(),
    id,
    issue,
    run: "test-run",
    limit: 4,
    reviewer: "gpt-6.3-astra",
  };
  write("stopped/independent-review.json", initialState);
  write("response", report([finding("moderate")]));
  const step = (mode, approval) =>
    JSON.parse(cli("scripts/review-loop.mjs", mode, stopped, ...(approval ? [approval] : [])));
  const initialRepair = step("run");
  assert.equal(initialRepair.decision, "repair");
  step("post", initialRepair.approval);
  write("stopped/review-input.json", {
    ...input,
    base,
    head: commit("partial"),
    answers: { F1: answer("Prevented duplicate writes") },
  });
  write("response", {
    ...report([
      { ...finding("high"), verify: "assistant" + ": private-sentinel" },
      finding("high", "F2"),
    ]),
    assessments: [],
  });
  const stop = step("run");
  assert.equal(stop.decision, "hold");
  assert.match(stop.comments[1], /Incomplete or unsafe assessment.*HIGH F1/s);
  assert.match(stop.comments[1], /HIGH F1.*file.*problem.*HIGH F2/s);
  assert.doesNotMatch(stop.comments[1], /private-sentinel/);
  assert.equal(stop.continuation, null);
  step("post", stop.approval);
  const renewal = step("show").continuation;
  assert.throws(() => step("continue", stop.approval));
  const restored = step("continue", renewal);
  assert.equal(restored.outstanding, "F1, F2");
  assert.throws(() => step("continue", renewal));
  const resumed = JSON.parse(readFileSync(join(stopped, "independent-review.json")));
  assert.equal(resumed.thread, restored.thread);
  assert.equal(resumed.rounds.at(-1).report.findings[0].severity, "high");
  assert.equal(resumed.continuations[0].limit, 4);
  const next = {
    ...input,
    base,
    head: commit("repair"),
    answers: { F1: answer("Persisted the original receipt"), F2: answer("Guarded a second write") },
  };
  assert.equal(turn(structuredClone(resumed), report(), next).decision, "hold");
  assert.equal(turn(structuredClone(resumed), report([], ["F1"]), next).decision, "hold");
  write("stopped/review-input.json", next);
  write("response", report([], ["F1", "F2"]));
  const pass = await main(["run", stopped], undefined, ({ packet }) => {
    assert.deepEqual(
      packet.prior.at(-1).findings.map((f) => f.id),
      ["F1", "F2"],
    );
    return {
      session: "fresh",
      model: resumed.reviewer,
      tokens: 33,
      report: report([], ["F1", "F2"]),
    };
  });
  assert.equal(pass.decision, "pass");
  step("post", pass.approval);
  assert.equal(requirePass(stopped, id, issue, base, next.head), input.criteria);
  for (const receipt of creates().slice(-2))
    assert.equal(JSON.parse(readFileSync(join(root, receipt))).parent.id, restored.thread);
  const receipts = new Set();
  const post = async (_, item, retry) => {
    if (!retry) {
      receipts.add(item.id);
      if (receipts.size === 1) throw Error("interrupted");
    }
    assert.ok(receipts.has(item.id));
    return item.id;
  };
  for (const [i, review] of [
    report([finding("high")]),
    report([finding("moderate", "F2")], ["F1"]),
    report([], ["F2"]),
  ].entries()) {
    const head = commit(i + 1);
    write("review-input.json", {
      ...input,
      head,
      base,
      answers: i ? { ["F" + i]: answer("Guarded update — regression case passed") } : {},
    });
    write("response", review);
    if (i === 1) {
      // Interrupt an actual repair process after its reviewer ID reaches disk.
      const crash = join(root, "crash");
      mkdirSync(crash);
      for (const file of ["run.json", "independent-review.json", "review-input.json"])
        write("crash/" + file, JSON.parse(readFileSync(join(root, file))));
      const executable = join(root, "codex");
      const normal = readFileSync(executable);
      writeFileSync(
        executable,
        `#!/usr/bin/env node
const fs=require("node:fs");
fs.readFileSync(0);
console.log(JSON.stringify({type:"thread.started",thread_id:"live-reviewer"}));
console.log(JSON.stringify({type:"turn.started"}));
console.log(JSON.stringify({type:"turn.completed",usage:{input_tokens:30,output_tokens:11}}));
setTimeout(()=>fs.writeFileSync(process.env.CODEX_HOME+"/finished","done"),1500);
`,
      );
      const controller = spawn(process.execPath, ["scripts/review-loop.mjs", "run", crash], {
        env: { ...process.env, TMPDIR: crash },
        stdio: "ignore",
      });
      const closed = new Promise((resolve) => controller.once("close", resolve));
      const readCrash = () => JSON.parse(readFileSync(join(crash, "independent-review.json")));
      for (let tries = 0; tries < 150 && !readCrash().attempt?.accounted; tries++)
        await new Promise((r) => setTimeout(r, 20));
      const attempt = readCrash().attempt;
      controller.kill("SIGTERM");
      await closed;
      writeFileSync(executable, normal);
      assert.equal(attempt.session, "live-reviewer");
      for (let tries = 0; tries < 200 && !existsSync(join(root, "finished")); tries++)
        await new Promise((r) => setTimeout(r, 20));
      assert.ok(existsSync(join(root, "finished")));
      rmdirSync(join(crash, "independent-review.json.lock"));
      const meta = JSON.parse(readFileSync(join(crash, "run.json")));
      write("crash/run.json", { ...meta, workspace: join(root, "missing") });
      const recovered = JSON.parse(cli("scripts/review-loop.mjs", "interrupt", crash, attempt.id));
      for (let count = 0; count < 2; count++)
        cli("scripts/review-loop.mjs", "post", crash, recovered.approval);
      const saved = readCrash().rounds.at(-1);
      assert.equal(saved.tokens, 41);
      assert.equal(readCrash().spent, 71);
      const continuation = JSON.parse(cli("scripts/review-loop.mjs", "show", crash)).continuation;
      cli("scripts/review-loop.mjs", "continue", crash, continuation);
      assert.equal(readCrash().continuations[0].spent, 71);
      // Continuation resumes the deadline only; limit and budget stay fixed.
      assert.equal(readCrash().budget, 400000);
      assert.equal(readCrash().limit, 8);
      assert.equal(readCrash().spent, 71);
      assert.equal(saved.session, "live-reviewer");
      assert.equal(saved.builder, input.builder);
      assert.equal(saved.builderModel, input.model);
      assert.equal(saved.attempt, attempt.id);
      assert.equal(saved.comments.length, 1);
      const interruptedBody = JSON.parse(readFileSync(join(root, saved.comments[0]))).body;
      assert.match(
        interruptedBody,
        /Reviewer interrupted.*Open findings — F1.*No independent disposition.*Guarded update.*node --test.*original ID/s,
      );
      assert.equal(interruptedBody.split("Guarded update").length, 2);
      assert.throws(() => requirePass(crash, id, issue, base, head));
      assert.equal(
        JSON.parse(readFileSync(join(root, saved.comments[0]))).parent.id,
        readCrash().thread,
      );
    }
    const preview = JSON.parse(
      execFileSync(process.execPath, ["scripts/review-loop.mjs", "run", root], {
        encoding: "utf8",
      }),
    );
    const packet = JSON.parse(readFileSync(join(root, "scope.json")));
    assert.equal(packet.scope, i ? "repair" : "full");
    assert.equal(packet.prior.length, Math.min(i, 1));
    assert.deepEqual(packet.reservedIds, ["F1", "F2"].slice(0, i));
    assert.match(packet.diff, new RegExp("^-" + i + "$", "m"));
    assert.match(packet.diff, new RegExp("^\\+" + (i + 1) + "$", "m"));
    assert.equal(preview.decision, i === 2 ? "pass" : "repair");
    if (i === 1) {
      const stale = join(root, "before-post");
      mkdirSync(stale);
      for (const file of ["run.json", "independent-review.json", "review-input.json"])
        write("before-post/" + file, JSON.parse(readFileSync(join(root, file))));
      write("before-post/run.json", {
        ...JSON.parse(readFileSync(join(root, "run.json"))),
        workspace: join(root, "missing"),
      });
      const execute = (mode, key) =>
        JSON.parse(cli("scripts/review-loop.mjs", mode, stale, ...(key ? [key] : [])));
      assert.throws(() => execute("post", preview.approval), /Preview the hold/);
      const held = execute("show");
      assert.equal(held.continuation, null);
      assert.equal(held.comments.length, 1);
      execute("post", held.approval);
      const published = JSON.parse(readFileSync(join(root, creates().at(-1))));
      assert.match(
        published.body,
        /prior snapshot.*Guarded update.*node --test.*original ID.*Reviewer verified fixes on the prior revision — F1.*F2/s,
      );
      assert.equal(
        published.parent.id,
        JSON.parse(readFileSync(join(root, "independent-review.json"))).thread,
      );
      assert.equal(execute("continue", execute("show").continuation).outstanding, "F2");
    }
    if (i === 1)
      for (const fault of ["promotion", "missing", "changed", "remote", "criteria", "base"]) {
        const recovery = join(root, "recovery-" + fault);
        mkdirSync(recovery);
        for (const file of ["run.json", "independent-review.json", "review-input.json"])
          write("recovery-" + fault + "/" + file, JSON.parse(readFileSync(join(root, file))));
        const before = creates().length;
        const postCLI = (approval) => cli("scripts/review-loop.mjs", "post", recovery, approval);
        write("interrupt", true);
        assert.throws(() => postCLI(preview.approval), /Linear request failed/);
        const loadRecovery = () =>
          JSON.parse(readFileSync(join(recovery, "independent-review.json")));
        if (fault === "promotion") denyActual(recovery);
        const sent = loadRecovery().pending;
        assert.equal(sent.parentId, loadRecovery().thread);
        if (fault === "promotion") write("prs", [{ ...pr, isDraft: false }]);
        else if (fault === "base") writeFileSync(join(root, "main-sha"), first);
        else if (fault === "criteria") write("changed-description", true);
        else if (fault === "remote") write("prs", [{ ...pr, isDraft: true, headRefOid: base }]);
        else if (fault === "missing") {
          const meta = JSON.parse(readFileSync(join(recovery, "run.json")));
          write("recovery-" + fault + "/run.json", { ...meta, workspace: join(root, "absent") });
        } else {
          const alternate = join(root, "alternate");
          git("clone", "-q", "--no-local", workspace, alternate);
          git("-C", alternate, "commit", "-qm", "concurrent", "--allow-empty");
          const meta = JSON.parse(readFileSync(join(recovery, "run.json")));
          write("recovery-" + fault + "/run.json", { ...meta, workspace: alternate });
        }
        assert.throws(() => postCLI(preview.approval), /Preview the hold/);
        const paused = JSON.parse(cli("scripts/review-loop.mjs", "show", recovery));
        assert.equal(paused.decision, "hold");
        assert.match(
          paused.comments[1],
          fault === "promotion"
            ? /Restore the PR to draft/
            : fault === "base"
              ? /Remote main changed/
              : fault === "criteria"
                ? /Linear acceptance criteria changed/
                : fault === "remote"
                  ? /Remote draft head changed/
                  : /Checkout changed/,
        );
        assert.match(paused.comments[1], /prior snapshot.*F2.*file.*problem.*fix.*Verify — test/s);
        postCLI(paused.approval);
        if (fault === "base") writeFileSync(join(root, "main-sha"), base);
        if (fault === "criteria") rmSync(join(root, "changed-description"));
        const comments = loadRecovery().rounds.at(-1).comments;
        assert.equal(comments.length, 2);
        assert.deepEqual(creates().slice(before), comments);
        assert.equal(comments[0], sent.id);
        assert.equal(JSON.parse(readFileSync(join(root, comments[1]))).parent.id, sent.parentId);
        write("prs", []);
      }
    const send = () => main(["post", root, preview.approval], post);
    if (!i) await assert.rejects(send, /interrupted/);
    assert.throws(() => requirePass(root, id, issue, base, head));
    await send();
    if (i === 2) {
      assert.equal(requirePass(root, id, issue, base, head), input.criteria);
      assert.throws(() => requirePass(root, id, issue, base, input.head));
    }
  }
  assert.equal(receipts.size, 5);
  write("review-input.json", { ...input, head: commit(4), base });
  write("response", report([finding("high", "F3"), finding("moderate", "F4")]));
  const reopened = await main(["run", root]);
  await main(["post", root, reopened.approval], post);
  const head = commit(5);
  write("review-input.json", {
    ...input,
    head,
    base,
    answers: {
      F3: answer("Validated the review receipt"),
      F4: {
        ...answer("Checked the current branch"),
        response: "Reject mismatched receipt.json revisions before changing branch.state",
        expected: "Stale receipt.json should put publication in a hold state [branch.state=hold]",
        check: "fixture stale branch guard",
        result: "Mismatched receipt.json revision triggered a hold state [branch.state=hold]",
      },
    },
  });
  const ledger = join(root, "independent-review.json");
  const prior = JSON.parse(readFileSync(ledger));
  prior.deadline = Date.now() + 1500;
  write("independent-review.json", prior);
  // The parent exits successfully while its descendant retains the output pipe.
  writeFileSync(join(root, "codex"), "#!/bin/sh\ncat >/dev/null || exit 1\nsleep 12 &\nexit 0\n");
  const started = performance.now();
  const hold = JSON.parse(
    execFileSync(process.execPath, ["scripts/review-loop.mjs", "run", root], {
      encoding: "utf8",
      timeout: 5000,
    }),
  );
  assert.ok(performance.now() - started < 4500);
  assert.match(hold.comments[0], /Validated the review receipt/);
  assert.match(hold.comments[0], /Mismatched receipt.json revision triggered a hold/);
  assert.match(hold.comments[1], /timed out/);
  assert.match(hold.comments[1], /F3, F4/);
  assert.equal(hold.decision, "hold");
  const expectedBody = [
    "**Builder · Round 5 · " + head.slice(0, 12) + "**",
    "F3 fixed — Validated the review receipt to prevent receipt.id changes in receipt.json Check — node --test — Retry kept the original ID abc123 in receipt.json [receipt.id=abc123]",
    "F4 fixed — Reject mismatched receipt.json revisions before changing branch.state Check — fixture stale branch guard — Mismatched receipt.json revision triggered a hold state [branch.state=hold]",
    "Checks — 1. node --test — Two deliveries produced one entry in receipt.json [receipt.entry=1]",
  ].join("\n\n");
  assert.equal(hold.comments[0], expectedBody);
  const initial = creates().length;
  const recovery = join(root, "lost-timeout");
  mkdirSync(recovery);
  for (const file of ["run.json", "independent-review.json", "review-input.json"])
    write("lost-timeout/" + file, JSON.parse(readFileSync(join(root, file))));
  write("interrupt", true);
  const postLost = (approval) => cli("scripts/review-loop.mjs", "post", recovery, approval);
  assert.throws(() => postLost(hold.approval), /Linear request failed/);
  const meta = JSON.parse(readFileSync(join(recovery, "run.json")));
  write("lost-timeout/run.json", { ...meta, workspace: join(root, "absent") });
  assert.throws(() => postLost(hold.approval), /Preview the hold/);
  const paused = JSON.parse(cli("scripts/review-loop.mjs", "show", recovery));
  assert.match(paused.comments[1], /Checkout changed.*timed out.*F3, F4/);
  postLost(paused.approval);
  postLost(paused.approval);
  const lost = JSON.parse(readFileSync(join(recovery, "independent-review.json")));
  assert.deepEqual(creates().slice(initial), lost.rounds.at(-1).comments);
  assert.equal(creates().length, initial + 2);
  assert.equal(JSON.parse(readFileSync(join(root, creates()[initial]))).body, expectedBody);
  assert.match(
    JSON.parse(readFileSync(join(root, creates()[initial + 1]))).body,
    /timed out.*F3, F4/,
  );
  assert.ok(!existsSync(join(root, "writes")));
  cli("scripts/review-loop.mjs", "post", root, hold.approval);
  cli("scripts/review-loop.mjs", "post", root, hold.approval);
  assert.equal(creates().length, initial + 4);
  denyActual(root);
  const finished = JSON.parse(readFileSync(ledger));
  assert.equal(finished.rounds.at(-1).usageUnknown, true);
  const ids = finished.rounds.at(-1).comments;
  assert.equal(ids.length, 2);
  for (const [index, id] of ids.entries()) {
    const receipt = JSON.parse(readFileSync(join(root, id)));
    assert.equal(receipt.parent.id, finished.thread);
    assert.equal(receipt.body, hold.comments[index]);
  }
  assert.ok(JSON.parse(readFileSync(join(root, "independent-review.json"))).stopped);
  assert.throws(() => requirePass(root, id, issue, base, head));
  async function unsupported(name) {
    const dir = join(root, name);
    mkdirSync(dir);
    write(name + "/run.json", JSON.parse(readFileSync(join(root, "run.json"))));
    write(name + "/review-input.json", {
      ...input,
      base,
      head: git("-C", workspace, "rev-parse", "HEAD"),
    });
    const preview = await main(["run", dir]);
    assert.equal(preview.decision, "hold");
    assert.match(preview.comments[0], /binary or submodule|Unsafe Git/);
  }
  writeFileSync(join(workspace, "bad"), Buffer.from([255, 254]));
  git("-C", workspace, "add", "bad");
  git("-C", workspace, "commit", "-qm", "invalid");
  await unsupported("invalid");
  git("-C", workspace, "rm", "-q", "bad");
  git("-C", workspace, "update-index", "--add", "--cacheinfo", "160000," + base + ",module");
  git("-C", workspace, "commit", "-qm", "gitlink");
  const sub = join(workspace, "module");
  git("init", "-q", sub);
  writeFileSync(join(sub, ".gitattributes"), "file filter=sentinel\n");
  writeFileSync(join(sub, "file"), "checked");
  git("-C", sub, "add", ".");
  git("-C", sub, "commit", "-qm", "fixture");
  const filter = "touch " + join(root, "filter-ran") + "; cat";
  git("-C", sub, "config", "filter.sentinel.clean", filter);
  writeFileSync(join(sub, "file"), "modified");
  await unsupported("gitlink");
  git("-C", workspace, "config", "diff.ignoreSubmodules", "all");
  await unsupported("suppressed");
  git("-C", workspace, "config", "filter.sentinel.clean", filter);
  writeFileSync(join(workspace, ".gitattributes"), "file filter=sentinel\n");
  writeFileSync(join(workspace, "file"), "modified");
  await unsupported("filter");
  assert.throws(() => readFileSync(join(root, "filter-ran")), /ENOENT/);
});

import { reviewSession } from "./review-session.mjs";
test("deadline expiring immediately before launch cannot turn into an unlimited timeout", async () => {
  const s = state();
  s.deadline = 2;
  let now = 0,
    called = false;
  assert.throws(
    () =>
      reviewRound(
        s,
        input,
        () => {
          called = true;
        },
        () => ++now,
      ),
    /Deadline/,
  );
  assert.equal(called, false);
  for (const timeout of [0, -1, 1800001])
    await assert.rejects(reviewSession({ timeout }), /timeout/);
});

test("cosmetic changes cannot replace distinct outcomes or workflow evidence", () => {
  const first = input.evidence[0];
  const second = {
    ...first,
    criterion: "Restored entry",
    workflow:
      "Restart and read the saved entry in receipt.json from disk after one restart [process.restart=1]",
    result: "Restart restored one entry from receipt.json [receipt.entry=1]",
  };
  const patch = { criteria: input.criteria + "\n* Restored entry", evidence: [first, second] };
  const assessment = report().assessments[0];
  const complete = {
    ...report(),
    assessments: [
      assessment,
      {
        number: 2,
        verified: true,
        basis:
          "After [process.restart=1] the restored entry matches one entry from the saved count after restart. " +
          second.result,
      },
    ],
  };
  assert.equal(turn(state(), complete, patch).decision, "pass");
  const multiline = {
    ...patch,
    criteria: input.criteria + "\n  and retain the original ID\n+ Restored entry",
  };
  assert.throws(() => turn(state(), complete, multiline), /distinct observed/);
  multiline.evidence = [{ ...first, criterion: "Receipt and retain the original ID" }, second];
  assert.throws(() => turn(state(), complete, multiline), /acceptance condition/);
  multiline.evidence[0] = {
    ...multiline.evidence[0],
    workflow:
      "Post receipt.json twice with initial ID abc123 and inspect the final ID [initial.id=abc123]",
    expected: "The receipt.json ID must retain the original ID abc123 [receipt.id=abc123]",
    result:
      "The two attempts did retain the original ID abc123 in receipt.json [receipt.id=abc123]",
  };
  const verified = {
    ...complete,
    assessments: [
      {
        ...assessment,
        basis:
          "After [initial.id=abc123] both writes retain the original receipt ID abc123 in receipt.json which matches the first write [receipt.id=abc123]",
      },
      complete.assessments[1],
    ],
  };
  assert.equal(turn(state(), verified, multiline).decision, "pass");
  const standalone = {
    criteria: "## Acceptance criteria\n* Preserve the original ID",
    evidence: [{ ...first, criterion: "Preserve the original ID" }],
  };
  assert.throws(() => turn(state(), report(), standalone), /acceptance condition/);
  for (const specimen of [standalone, multiline]) {
    const positive = { ...multiline.evidence[0], criterion: specimen.evidence[0].criterion };
    for (const key of ["expected", "workflow", "result"]) {
      for (const spelling of ["abc1234", "ABC123", "abc123 changed to final ID def456"]) {
        const invalid = { ...positive, [key]: positive[key].replace("abc123", spelling) };
        assert.throws(
          () =>
            turn(state(), verified, {
              ...specimen,
              evidence: [invalid, ...specimen.evidence.slice(1)],
            }),
          /acceptance condition|criterion-specific/,
        );
      }
    }
    for (const invalid of [
      JSON.parse(JSON.stringify(positive).replaceAll("abc123", "original")),
      { ...positive, workflow: positive.workflow.replaceAll("abc123", "def456") },
    ])
      assert.throws(
        () =>
          turn(state(), verified, {
            ...specimen,
            evidence: [invalid, ...specimen.evidence.slice(1)],
          }),
        /acceptance condition|criterion-specific/,
      );
  }
  standalone.evidence = [{ ...multiline.evidence[0], criterion: "Preserve the original ID" }];
  assert.equal(
    turn(state(), { ...report(), assessments: [verified.assessments[0]] }, standalone).decision,
    "pass",
  );
  for (const wording of ["Preserve the original receipt ID", "Retain the same identifier"]) {
    for (const prefix of ["", "Receipt\n  and "]) {
      const criteria = "## Acceptance criteria\n* " + prefix + wording;
      const criterion = (prefix + wording).replace(/\s+/g, " ");
      const entry = {
        ...standalone.evidence[0],
        criterion,
        result: criterion + " in receipt.json with ID abc123 [receipt.id=abc123]",
      };
      const proof = {
        ...report(),
        assessments: [
          {
            number: 1,
            verified: true,
            basis:
              criterion +
              " in receipt.json matches the recorded initial ID abc123 [initial.id=abc123] after the retry [receipt.id=abc123]",
          },
        ],
      };
      assert.equal(turn(state(), proof, { criteria, evidence: [entry] }).decision, "pass");
      for (const bad of [
        {
          ...first,
          criterion,
          result: criterion + " with one entry in receipt.json [receipt.entry=1]",
        },
        { ...entry, workflow: entry.workflow.replaceAll("abc123", "abc456") },
      ])
        assert.throws(
          () => turn(state(), proof, { criteria, evidence: [bad] }),
          /acceptance condition/,
        );
    }
  }
  const nested = {
    ...patch,
    criteria: input.criteria + "\n### Recovery\n+ Restored entry\n## Notes\nNot part of acceptance",
  };
  assert.throws(() => turn(state(), report(), { criteria: nested.criteria }), /one result/);
  assert.equal(turn(state(), complete, nested).decision, "pass");
  assert.throws(
    () =>
      turn(state(), complete, {
        ...multiline,
        criteria: multiline.criteria + "\nUnlisted requirement",
      }),
    /single acceptance/,
  );
  for (const bad of [
    {
      target: "fixture",
      workflow: "Run the fixture and inspect its result",
      expected: "The fixture should work",
      result: "All fixture checks succeeded",
    },
    {
      target: "suite",
      workflow: "Start the suite from scratch",
      expected: "The suite checks must pass",
      result: "The suite checks all passed",
    },
    { workflow: "Run all tests" },
    { workflow: first.workflow + " 2" },
    { result: "Everything passed for case 2" },
    { result: first.result + " 2" },
  ]) {
    assert.throws(() =>
      turn(state(), complete, { ...patch, evidence: [first, { ...second, ...bad }] }),
    );
  }
  assert.throws(
    () =>
      turn(
        state(),
        {
          ...complete,
          assessments: [assessment, { ...assessment, number: 2, basis: assessment.basis + " 2" }],
        },
        patch,
      ),
    /assessment/,
  );
});

test("a resumed builder receipt never authorizes the next write after promotion", async () => {
  const s = state();
  turn(s, report([finding("high")]));
  await deliver(
    s,
    async (item) => item.id,
    () => {},
  );
  turn(s, report([finding("high")]), {
    head: "c".repeat(40),
    answers: { F1: answer("Added a regression guard") },
  });
  await assert.rejects(
    deliver(
      s,
      async () => {
        throw Error("lost");
      },
      () => {},
    ),
  );
  const operations = [];
  await assert.rejects(
    deliver(
      s,
      async (item, retry) => {
        operations.push(retry);
        return item.id;
      },
      () => {},
      () => {
        throw Error("promoted");
      },
    ),
    /promoted/,
  );
  assert.deepEqual(operations, [true]);
  assert.equal(s.rounds.at(-1).comments.length, 1);
  assert.ok(!s.pending);
});

test("interrupted attempt can post a hold without a workspace", async (t) => {
  const root = mkdtempSync(join(tmpdir(), "interrupted-"));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  writeFileSync(
    join(root, "run.json"),
    JSON.stringify({
      issue_key: input.issue,
      issue_id: "fixture",
      repo: "sondy91/software-factory",
      base: "main",
      base_sha: input.base,
    }),
  );
  const file = join(root, "independent-review.json");
  const s = state();
  s.id = "fixture";
  s.attempt = { id: "attempt", head: input.head, session: null, tokens: null };
  writeFileSync(file, JSON.stringify(s));
  const preview = await main(["interrupt", root, "attempt"]);
  assert.equal(preview.decision, "hold");
  await main(["post", root, preview.approval], async (_, item) => item.id);
  assert.equal(JSON.parse(readFileSync(file)).rounds[0].attempt, "attempt");
});

test("unsafe inputs identify the source without repeating private text", () => {
  const sentinel = "bearer " + "private";
  assert.throws(
    () => turn(state(), report(), { builder: sentinel }),
    /^Error: Unsafe or missing builder identity$/,
  );
  assert.throws(
    () => turn(state(), report(), { model: sentinel }),
    /^Error: Unsafe or missing builder model$/,
  );
  assert.throws(
    () => turn(state(), { ...report(), summary: sentinel }),
    /^Error: Unsafe or missing reviewer text$/,
  );
});

test("a named target alone cannot substantiate a criterion, reply or assessment", () => {
  const generic = {
    target: "fixture.test",
    workflow: "Run fixture.test and inspect its result",
    expected: "The fixture.test should work",
    result: "The fixture.test checks succeeded",
    check: "node --test",
  };
  assert.throws(
    () => turn(state(), report(), { evidence: [{ ...input.evidence[0], ...generic }] }),
    /criterion-specific/,
  );
  const s = state();
  turn(s, report([finding("moderate")]));
  assert.throws(
    () =>
      turn(s, report([], ["F1"]), {
        head: "c".repeat(40),
        answers: {
          F1: {
            ...generic,
            dispute: false,
            response: "Made the necessary changes in fixture.test",
          },
        },
      }),
    /affected location/,
  );
  const r = report();
  r.assessments[0].basis = "The receipt.json behaved as expected";
  assert.throws(() => turn(state(), r), /assessment/);
  const mismatch = {
    ...input.evidence[0],
    expected: "The receipt.json file should contain two entry records [receipt.entry=2]",
  };
  assert.throws(() => turn(state(), report(), { evidence: [mismatch] }), /assessment/);
});

test("private extras, generic measurements and contradictory repairs never reach review", () => {
  let calls = 0;
  const spy = () => {
    calls++;
    throw Error("transport called");
  };
  const generic = {
    ...input.evidence[0],
    target: "fixture.test",
    workflow: "Run fixture.test and inspect its result",
    expected: "The fixture.test should work [fixture.status=green]",
    result: "The fixture.test checks succeeded [fixture.status=green]",
  };
  for (const bad of [
    generic,
    { ...input.evidence[0], ["trans" + "cript"]: "user" + ": private-sentinel" },
    { ...input.evidence[0], check: "node --test " + "password=" + "private-sentinel" },
  ])
    assert.throws(() =>
      reviewRound(
        state(),
        {
          ...input,
          criteria: input.criteria + "\n* Restored entry",
          evidence: [input.evidence[0], { ...bad, criterion: "Restored entry" }],
        },
        spy,
      ),
    );
  const s = state();
  turn(s, report([finding("moderate")]));
  const valid = JSON.parse(
    readFileSync("docs/INDEPENDENT-REVIEW.md", "utf8").match(/`(\{"F1":.*?\})`/)[1],
  );
  const next = { ...input, head: "e".repeat(40), answers: valid };
  for (const extra of [
    { raw: "assistant" + ": private-sentinel" },
    { result: valid.F1.result.replace("=0", "=2") },
  ])
    assert.throws(
      () => reviewRound(s, { ...next, answers: { F1: { ...valid.F1, ...extra } } }, spy),
      /affected location/,
    );
  assert.equal(calls, 0);
  assert.equal(turn(s, report([], ["F1"]), next).decision, "pass");
});

test("prefixed credential assignments and generic scores fail before transport", () => {
  let calls = 0;
  const spy = () => {
    calls++;
    throw Error("transport called");
  };
  const s = state();
  turn(s, report([finding("high")]));
  for (const name of [
    "DATABASE_PASSWORD",
    "APP_TOKEN",
    "SERVICE_API_KEY",
    "clientSecret",
    "refreshToken",
  ]) {
    const sentinel = name + "=" + "private-sentinel";
    assert.throws(
      () => reviewRound(state(), { ...input, diff: "+const " + sentinel + ";" }, spy),
      /sensitive candidate diff/,
    );
    assert.throws(
      () => reviewRound(state(), { ...input, criteria: sentinel + "\n" + input.criteria }, spy),
      /Unsafe criterion/,
    );
    assert.throws(
      () =>
        reviewRound(
          state(),
          { ...input, evidence: [{ ...input.evidence[0], check: "node --test " + sentinel }] },
          spy,
        ),
      /criterion check/,
    );
    assert.throws(
      () => reviewRound(s, { ...input, answers: { F1: answer(sentinel) } }, spy),
      /affected location/,
    );
    assert.throws(() => turn(state(), { ...report(), summary: sentinel }), /reviewer text/);
  }
  const evidence = ["fixture.test", "another.test"].map((target, i) => ({
    target,
    criterion: i ? "Restored entry" : "Receipt",
    workflow: "Run " + target + " and inspect its score after two attempts [post.attempts=2]",
    expected: "The " + target + " score should be acceptable [fixture.score=1]",
    result: "The " + target + " score was acceptable [fixture.score=1]",
    check: "node --test",
  }));
  assert.throws(
    () =>
      reviewRound(
        state(),
        { ...input, criteria: input.criteria + "\n* Restored entry", evidence },
        spy,
      ),
    /criterion-specific/,
  );
  assert.equal(calls, 0);
  const vague = report();
  vague.assessments[0].basis = "The receipt.json behaved as expected [receipt.entry=1]";
  assert.throws(() => turn(state(), vague), /assessment/);
});

test("a new blocker survives omitted prior findings and malformed adjacent findings", () => {
  const s = state();
  turn(s, report([finding("moderate")]));
  const next = { head: "c".repeat(40), answers: { F1: answer("Prevented duplicate updates") } };
  const held = turn(
    s,
    report([
      finding("high", "F2"),
      { ...finding("low", "F3"), problem: "assistant" + ": private-sentinel" },
    ]),
    next,
  );
  assert.equal(held.decision, "hold");
  assert.deepEqual(
    held.report.findings.map((f) => f.id),
    ["F2", "F1"],
  );
  // The malformed F3 is withheld for re-derivation, not persisted as a
  // placeholder that would block every later round.
  assert.deepEqual(held.withheld, ["F3"]);
  assert.doesNotMatch(JSON.stringify(held), /private-sentinel/);
  const fresh = state();
  turn(fresh, report([finding("moderate")]));
  const omitted = turn(fresh, report([finding("high", "F2")]), next);
  assert.equal(omitted.decision, "hold");
  assert.deepEqual(
    omitted.report.findings.map((f) => f.id),
    ["F2", "F1"],
  );
});

test("private command arguments stop before transport and generic ratings cannot pass", () => {
  let calls = 0;
  const spy = () => {
    calls++;
    throw Error("transport called");
  };
  for (const argument of [
    ...["token", "password", "api-key", "client-secret"].map(
      (flag) => "node --test --" + flag + " private-sentinel",
    ),
    ...[" -u ", " -u", " --user="].map(
      (flag) => ["curl", "--silent"].join(" ") + flag + "demo:private-sentinel",
    ),
  ]) {
    const s = state();
    turn(s, report([finding("moderate")]));
    assert.throws(
      () => reviewRound(state(), { ...input, diff: "+" + argument }, spy),
      /sensitive candidate/,
    );
    assert.throws(
      () =>
        reviewRound(
          state(),
          { ...input, evidence: [{ ...input.evidence[0], check: argument }] },
          spy,
        ),
      /criterion check/,
    );
    assert.throws(
      () =>
        reviewRound(
          s,
          {
            ...input,
            answers: { F1: { ...answer("Protected the first write"), check: argument } },
          },
          spy,
        ),
      /reply check/,
    );
    assert.throws(() => turn(state(), { ...report(), summary: argument }), /reviewer text/);
  }
  for (const prefix of ["+", "-", " "])
    for (const sample of [
      "DB_PASSWORD" + "=demo.private-sentinel!",
      "assistant" + ": private-sentinel",
      "user" + ": private-sentinel",
    ]) {
      assert.throws(
        () => reviewRound(state(), { ...input, diff: prefix + sample }, spy),
        /sensitive candidate/,
      );
    }
  for (const prefix of ["+", "-", " "])
    for (const scheme of ["postgresql", "https"]) {
      const uri = scheme + "://" + "demo:private-sentinel" + "@example.invalid/test";
      assert.throws(
        () => reviewRound(state(), { ...input, diff: prefix + "DATABASE_URL=" + uri }, spy),
        /sensitive candidate/,
      );
      assert.throws(
        () => reviewRound(state(), { ...input, criteria: input.criteria + "\n" + uri }, spy),
        /Unsafe criterion/,
      );
    }
  assert.equal(calls, 0);
  const evidence = ["quality", "rating"].map((property, i) => ({
    criterion: i ? "Remove retired branches" : "Receipt",
    target: "fixture.test",
    check: "node --test",
    workflow: "Run fixture.test and inspect " + property + " after two attempts [post.attempts=2]",
    expected: "The fixture.test " + property + " should be acceptable [fixture." + property + "=1]",
    result: "The fixture.test " + property + " was acceptable [fixture." + property + "=1]",
  }));
  const assessments = evidence.map((entry, i) => ({
    number: i + 1,
    verified: true,
    basis: "After [post.attempts=2] this matches what we generally expected here. " + entry.result,
  }));
  assert.throws(
    () =>
      turn(
        state(),
        { ...report(), assessments },
        { criteria: input.criteria + "\n+ Remove retired branches", evidence },
      ),
    /criterion-specific/,
  );
});

test("evaluative states do not count as literal lifecycle observations", () => {
  const evidence = ["first.test", "second.test"].map((target, i) => ({
    criterion: i ? "Remove retired branches" : "Preserve the original ID",
    target,
    check: "node --test",
    workflow: "Run " + target + " and inspect state after two attempts [post.attempts=2]",
    expected: "The " + target + " state should be acceptable [fixture.state=acceptable]",
    result: "The " + target + " state was acceptable [fixture.state=acceptable]",
  }));
  const assessments = evidence.map((entry, i) => ({
    number: i + 1,
    verified: true,
    basis: "After [post.attempts=2] this matches what we generally expected here. " + entry.result,
  }));
  assert.throws(
    () =>
      turn(
        state(),
        { ...report(), assessments },
        {
          criteria: "## Acceptance criteria\n* Preserve the original ID\n+ Remove retired branches",
          evidence,
        },
      ),
    /criterion-specific/,
  );
});

test("an untrusted finding identifier holds for manual reconciliation without publication of the identifier", () => {
  const ledger = state();
  const held = turn(ledger, report([finding("high", "private-sentinel")]));
  assert.equal(held.decision, "hold");
  assert.equal(ledger.manualReconciliation, true);
  assert.doesNotMatch(JSON.stringify(held), /private-sentinel/);
  assert.match(held.report.summary, /Manual reconciliation/);
});

test("access keys and serialized conversations cannot enter review or public feedback", () => {
  let calls = 0;
  const spy = () => {
    calls++;
    throw Error("unexpected transport");
  };
  const s = state();
  turn(s, report([finding("high")]));
  const record = JSON.stringify({ role: "assistant", content: "private-sentinel" });
  const encoded = ["password", "token", "authorization"].flatMap((k) => {
    const raw = JSON.stringify({ [k]: "private-sentinel" });
    return [raw, JSON.stringify(raw), JSON.stringify(JSON.stringify(raw))];
  });
  for (const value of [
    ...encoded,
    ...[" -b ", " -b", " -sSb"].map((flag) => "curl" + flag + "session=private-sentinel"),
    ...["Cookie", "Set-Cookie"].map((name) => name + ": session=private-sentinel"),
    ["AWS", "SECRET", "ACCESS", "KEY"].join("_") + "=private-sentinel",
    record,
    JSON.stringify(record),
  ]) {
    for (const prefix of ["+", "-", " "])
      assert.throws(
        () => reviewRound(state(), { ...input, diff: prefix + value }, spy),
        /sensitive candidate/,
      );
    assert.throws(
      () =>
        reviewRound(
          state(),
          { ...input, evidence: [{ ...input.evidence[0], check: "node --test " + value }] },
          spy,
        ),
      /criterion check/,
    );
    assert.throws(
      () => reviewRound(state(), { ...input, criteria: value + "\n" + input.criteria }, spy),
      /Unsafe criterion/,
    );
    assert.throws(
      () => reviewRound(s, { ...input, answers: { F1: answer(value) } }, spy),
      /affected location/,
    );
    assert.throws(() => turn(state(), { ...report(), summary: value }), /reviewer text/);
    const held = turn(state(), report([{ ...finding("high"), problem: value }]));
    assert.doesNotMatch(JSON.stringify(held), /private-sentinel/);
    assert.equal(held.decision, "hold");
  }
  assert.equal(calls, 0);
});

test("a contradictory verified comparison cannot authorize a pass", () => {
  for (const word of [
    "differs",
    "contradicts",
    "cannot verify",
    "never matches",
    "does not match",
    "matches but conflicts",
  ]) {
    const candidate = report();
    candidate.assessments[0].basis = candidate.assessments[0].basis.replace("matches", word);
    const ledger = state();
    assert.throws(() => turn(ledger, candidate), /assessment/);
    assert.ok(!ready(ledger, input));
  }
  assert.equal(turn(state(), report()).decision, "pass");
});

test("measurement annotations and the target cannot supply the comparison", () => {
  const candidate = report();
  candidate.assessments[0].basis =
    "receipt.json matches what we expected in this case [post.attempts=2] [receipt.entry=1]";
  const ledger = state();
  assert.throws(() => turn(ledger, candidate), /assessment/);
  assert.ok(!ready(ledger, input));
  assert.equal(turn(state(), report()).decision, "pass");
});

test("an open ID cannot migrate to an unrelated defect", () => {
  const ledger = state();
  const original = { ...finding("high"), problem: "Duplicate write", location: "receipt.json" };
  turn(ledger, report([original]));
  const changed = { ...original, problem: "Timeout", location: "worker.sh" };
  const held = turn(ledger, report([changed]), {
    head: "c".repeat(40),
    answers: { F1: answer("Deduplicated the writer") },
  });
  assert.equal(held.decision, "hold");
  assert.deepEqual(held.report.findings, [original]);
  assert.equal(ledger.manualReconciliation, true);
  assert.throws(() => turn(ledger, report([], ["F1"])), /paused/);
});

test("counter observations cannot contradict their annotations", () => {
  for (const count of [
    "0.1 entries",
    "2/1 entries",
    "2 / 1 entries",
    "0 to 1 entries",
    "between 0 and 1 entries",
    "-1 entry",
    "two entry records",
    "two entries",
    "2 entries",
    "one entry and two entries",
  ]) {
    const evidence = [
      {
        ...input.evidence[0],
        result: "Two deliveries produced " + count + " in receipt.json [receipt.entry=1]",
      },
    ];
    const ledger = state();
    assert.throws(
      () => turn(ledger, report(), { evidence }),
      /acceptance condition|criterion-specific/,
    );
    assert.ok(!ready(ledger, input));
  }
  assert.equal(turn(state(), report()).decision, "pass");
});

test("logical shell lines are screened before raw patch delivery", () => {
  let calls = 0;
  for (const prefix of ["+", "-", " "])
    for (const flag of ["-b ", "-b", "-sSb"]) {
      const diff =
        prefix +
        "curl --silent " +
        String.fromCharCode(92) +
        "\n" +
        prefix +
        "  " +
        flag +
        "session=private-sentinel";
      assert.throws(
        () =>
          reviewRound(state(), { ...input, diff }, () => {
            calls++;
          }),
        /sensitive candidate/,
      );
    }
  assert.equal(calls, 0);
});

test("continued cookie arguments in the description stop before reviewer transport", () => {
  let calls = 0;
  for (const flag of ["-b ", "-b", "-sSb"]) {
    const command =
      "curl --silent " + String.fromCharCode(92) + "\n   " + flag + "session=private-sentinel";
    assert.throws(
      () =>
        reviewRound(
          state(),
          { ...input, criteria: command + "\n" + input.criteria },
          () => calls++,
        ),
      /Unsafe criterion text/,
    );
  }
  assert.equal(calls, 0);
});

test("state and count measurements must agree with the evidence and repair prose", () => {
  const lifecycle = {
    ...input.evidence[0],
    workflow: "Read the receipt.json state after two attempts [post.attempts=2]",
    expected: "The receipt.json state should be hold [branch.state=hold]",
    result: "The receipt.json entered the hold state [branch.state=hold]",
  };
  const reviewed = report();
  reviewed.assessments[0].basis =
    "After two attempts [post.attempts=2] the receipt state in receipt.json matches the expected hold state [branch.state=hold]";
  assert.equal(turn(state(), reviewed, { evidence: [lifecycle] }).decision, "pass");
  for (const key of ["expected", "result"])
    assert.throws(
      () =>
        turn(state(), reviewed, {
          evidence: [{ ...lifecycle, [key]: lifecycle[key].replace("hold", "ready") }],
        }),
      /criterion-specific/,
    );
  const ledger = state();
  turn(ledger, report([finding("high")]));
  const reply = {
    ...answer("Guarded duplicate deliveries"),
    response: "Guarded the receipt.entry count in receipt.json",
    expected: input.evidence[0].expected,
    result: input.evidence[0].result,
  };
  const next = { head: "e".repeat(40), answers: { F1: reply } };
  for (const key of ["expected", "result"])
    assert.throws(
      () =>
        turn(ledger, report([], ["F1"]), {
          ...next,
          answers: {
            F1: { ...reply, [key]: reply[key].replace("one entry", "two entry records") },
          },
        }),
      /affected location/,
    );
  assert.equal(turn(ledger, report([], ["F1"]), next).decision, "pass");
});

test("logical assignments in descriptions and raw patches stop before transport", () => {
  let calls = 0;
  const spy = () => {
    calls++;
    throw Error("unexpected launch");
  };
  const continuation = String.fromCharCode(92) + "\n";
  const unsafe = "DB_PASS" + continuation + "WORD=private-sentinel";
  assert.throws(
    () => reviewRound(state(), { ...input, criteria: unsafe + "\n" + input.criteria }, spy),
    /Unsafe criterion/,
  );
  for (const prefix of ["+", "-", " "]) {
    const diff = prefix + unsafe.replace("\n", "\n" + prefix);
    assert.throws(() => reviewRound(state(), { ...input, diff }, spy), /sensitive candidate/);
  }
  assert.equal(calls, 0);
  assert.equal(
    turn(state(), report(), {
      diff: "+echo " + continuation + "+ example",
      criteria: "echo " + continuation + "example\n" + input.criteria,
    }).decision,
    "pass",
  );
});

test("three stalled reviews pause even when findings rotate, severity improvement resets the trend", () => {
  for (const severity of ["moderate", "high"]) {
    const s = state();
    turn(s, report([finding("high")]));
    turn(s, report([finding(severity, "F2")], ["F1"]), {
      head: "c".repeat(40),
      answers: { F1: answer("Protected retry") },
    });
    const third = turn(s, report([finding(severity, "F3")], ["F2"]), {
      head: "d".repeat(40),
      answers: { F2: answer("Fixed second retry") },
    });
    if (severity === "high") {
      assert.equal(third.decision, "hold");
      assert.match(third.reason, /Three repair reviews/);
      assert.equal(s.stopped, true);
      assert.equal(third.report.findings[0].id, "F3");
    } else assert.equal(third.decision, "repair");
  }
});

test("only optional moderate impacts can pass with verified evidence and explicit approval", () => {
  for (const impact of ["maintainability", "defensive", "unlikely-edge"]) {
    const suggestion = { ...finding("moderate"), impact };
    const optional = report([suggestion, finding("low", "F2")]);
    assert.equal(turn(state(), optional).decision, "pass");
    assert.equal(decide({ ...optional, verdict: "repair" }), "hold");
    assert.equal(
      turn(state(), {
        ...optional,
        assessments: optional.assessments.map((a) => ({ ...a, verified: false })),
      }).decision,
      "hold",
    );
    for (const severity of ["critical", "high"])
      assert.equal(decide(report([{ ...suggestion, severity }])), "repair");
    assert.throws(() => decide(optional, [report([finding("moderate")])]), /downgrade/);
  }
  for (const severity of ["moderate", "low"])
    assert.equal(decide(report([{ ...finding(severity), impact: "defect" }])), "repair");
  assert.throws(
    () => decide(report([{ ...finding("moderate"), impact: "unknown" }])),
    /Invalid finding/,
  );
});

test("mixed review needs a reply only for the defect and preserves the advisory", () => {
  const s = state();
  const suggestion = { ...finding("moderate", "F2"), impact: "defensive" };
  const defect = { ...finding("moderate"), impact: "defect" };
  const first = turn(s, report([suggestion, defect]));
  assert.equal(first.decision, "repair");
  assert.equal(first.report.findings[0].id, "F1");
  const second = turn(s, report([suggestion], ["F1"]), {
    head: "c".repeat(40),
    answers: { F1: answer("Guarded retry") },
  });
  assert.equal(second.decision, "pass");
});

test("a count of zero supports review but contradictory counts cannot pass", () => {
  const evidence = [
    {
      ...input.evidence[0],
      workflow: "Check removal count in receipt.json after two attempts [post.attempts=2]",
      expected: "The receipt.json removal count is zero [receipt.count=0]",
      result: "The receipt.json removal count was 0 [receipt.count=0]",
    },
  ];
  for (const value of [
    "0",
    "0.",
    "0. One check completed",
    "0 and 2 attempts",
    "zero",
    "1",
    "0.5",
    "0 to 1",
    "0 and 1",
    "0 and a second count of 0.5",
    "0 and a second count of 1",
  ]) {
    const candidate = report();
    candidate.assessments[0].basis =
      "After two attempts [post.attempts=2] receipt.json matches the expected receipt removal count of " +
      value +
      " [receipt.count=0]";
    const run = () => turn(state(), candidate, { evidence });
    if (["0", "0.", "0. One check completed", "0 and 2 attempts", "zero"].includes(value))
      assert.equal(run().decision, "pass");
    else assert.throws(run, /assessment/);
  }
});

test("a labeled attempt count can precede an independent entry measurement", () => {
  const evidence = [
    {
      ...input.evidence[0],
      workflow: "Check entries in receipt.json after two attempts [post.attempts=2]",
      expected: "The receipt.json file must contain zero entries [receipt.entries=0]",
      result: "The receipt.json attempt count was 2 and 0 entries remained [receipt.entries=0]",
    },
  ];
  const candidate = report();
  candidate.assessments[0].basis =
    "After two attempts [post.attempts=2] receipt.json attempt count was 2 and 0 entries remained, which matches the expected receipt [receipt.entries=0]";
  assert.equal(turn(state(), candidate, { evidence }).decision, "pass");
});

test("fractions and ranges cannot supply either endpoint as an observed count", () => {
  for (const amount of ["1/2", "1 / 2", "1-2", "1.2", "1%", "-1"]) {
    for (const prose of ["entry count of " + amount, "entry count is 1 and count of " + amount]) {
      const entry = {
        ...input.evidence[0],
        workflow: "Check receipt.json entry count after two attempts [post.attempts=2]",
        expected: "The receipt.json entry count is 1 [receipt.count=1]",
        result: "The receipt.json recorded " + prose + " [receipt.count=1]",
      };
      assert.throws(() => turn(state(), report(), { evidence: [entry] }), /criterion-specific/);
    }
  }
});

test("synthetic authentication fixture descriptions retain blockers without relaxing secret screening", () => {
  const phrase = ["synthetic", "bearer", "fixture"].join(" ");
  const problem = "The sole " + phrase + " does not cover these paths.";
  const issue = { ...finding("high"), problem };
  const ledger = state();
  const result = turn(ledger, report([issue]));
  assert.equal(result.decision, "repair");
  assert.equal(
    result.report.findings[0].problem,
    "The sole synthetic authentication fixture does not cover these paths.",
  );
  assert.ok(!JSON.stringify(ledger).includes(phrase));
  for (const suffix of [".", ", then retry.", "!", "?"]) {
    const punctuated = { ...issue, problem: "Verify the " + phrase + suffix };
    const checked = turn(state(), report([punctuated]));
    assert.equal(checked.decision, "repair");
    assert.equal(
      checked.report.findings[0].problem,
      "Verify the synthetic authentication fixture" + suffix,
    );
  }
  for (const unsafe of [
    phrase + ".private",
    phrase + ",private",
    problem + " Bearer " + "private",
    phrase + "-private",
    "Bearer " + "private",
  ]) {
    const held = state();
    assert.equal(turn(held, report([{ ...issue, problem: unsafe }])).decision, "hold");
    assert.ok(!JSON.stringify(held).includes("private"));
  }
  assert.equal(turn(state(), report([{ ...issue, severity: "low" }])).decision, "hold");
});

test("compact review packets retain full ledger checks for repeated resolutions and reused IDs", () => {
  for (const reuse of [false, true]) {
    const s = state();
    turn(s, report([finding("high")]));
    turn(s, report([finding("high", "F2")], ["F1"]), {
      head: "c".repeat(40),
      answers: { F1: answer("Protected receipt") },
    });
    const current = report(reuse ? [finding("high", "F1")] : [], reuse ? ["F2"] : ["F1", "F2"]);
    const result = turn(s, current, {
      head: "d".repeat(40),
      answers: { F2: answer("Fixed retry") },
    });
    assert.equal(result.decision, reuse ? "hold" : "pass");
  }
});
