import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { prepareHandoff } from "./prepare-factory-handoff.mjs";

const issueId = "7e444266-4adc-4eac-a0ba-2f8455d6e683";
const head = `factory-eval/${issueId}`;

function fixture(t) {
  const workspace = mkdtempSync(join(tmpdir(), "factory-handoff-"));
  t.after(() => rmSync(workspace, { recursive: true, force: true }));
  const git = (...args) =>
    execFileSync("git", ["-C", workspace, ...args], { encoding: "utf8", stdio: "pipe" }).trim();
  git("init", "-b", "main");
  git("config", "user.name", "Factory fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(workspace, "README.md"), "Base\n");
  git("add", "README.md");
  git("commit", "-m", "Base");
  const baseCommit = git("rev-parse", "HEAD");
  git("switch", "-c", head);
  writeFileSync(join(workspace, "README.md"), "Worker change\n");
  git("commit", "-am", "Worker result");
  return {
    git,
    input: {
      workspace,
      issueId,
      issueUrl: "https://linear.app/austins-personal-workspace/issue/AS-999/fixture",
      base: "main",
      baseCommit,
      commit: git("rev-parse", "HEAD"),
      evidence: "git diff --check passed",
    },
  };
}

test("prepares a draft payload from a clean single-issue worker commit", (t) => {
  const { input, git } = fixture(t);
  const result = prepareHandoff(input);
  assert.equal(result.commit, input.commit);
  assert.equal(result.baseCommit, input.baseCommit);
  assert.deepEqual(
    { ...result.pullRequest, body: undefined },
    { title: "Factory handoff for AS-999", head, base: "main", draft: true, body: undefined },
  );
  for (const value of [input.issueUrl, input.commit, input.evidence]) {
    assert.ok(result.pullRequest.body.includes(value));
  }
  assert.equal(git("remote"), "");
  assert.equal(git("status", "--porcelain"), "");
});

test("rejects wrong issue branches, dirty workspaces, and stale commits", (t) => {
  const { input, git } = fixture(t);
  assert.throws(() => prepareHandoff({ ...input, commit: input.baseCommit }), /HEAD/);
  git("switch", "main");
  assert.throws(() => prepareHandoff(input), /worker branch/);
  git("switch", head);
  writeFileSync(join(input.workspace, "untracked"), "Untracked\n");
  assert.throws(() => prepareHandoff(input), /uncommitted/);
});

test("rejects a mismatched base, missing evidence, and empty commits", (t) => {
  const { input, git } = fixture(t);
  assert.throws(() => prepareHandoff({ ...input, baseCommit: input.commit }), /scratch base/);
  assert.throws(() => prepareHandoff({ ...input, evidence: " " }), /test evidence/);
  git("commit", "--allow-empty", "-m", "Empty worker result");
  assert.throws(
    () => prepareHandoff({ ...input, baseCommit: input.commit, commit: git("rev-parse", "HEAD") }),
    /no file changes/,
  );
});
