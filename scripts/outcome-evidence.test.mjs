import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const fixture = JSON.parse(
  readFileSync(new URL("../docs/fixtures/as-104-outcome-replay.json", import.meta.url), "utf8"),
);

// Intentionally test-only: a single historical observation per source. This does not
// authenticate inputs, reconcile revisions, persist events, or authorize any operation.
function replay({ candidate, check, merge }) {
  const coversCandidate = (observation) =>
    observation?.repository_id === candidate.repository_id &&
    observation.head_sha === candidate.head_sha;

  return {
    exactCandidateCI:
      coversCandidate(check) &&
      check.workflow === "Quality" &&
      check.job === "Repository quality" &&
      check.status === "completed" &&
      check.conclusion === "success",
    mergedToIntendedBase:
      coversCandidate(merge) &&
      merge.pr_number === candidate.pr_number &&
      merge.merged === true &&
      merge.base_ref === candidate.base_ref &&
      /^[0-9a-f]{40}$/.test(merge.merge_sha),
  };
}

test("AS-104 replay proves CI and merge but leaves human acceptance unknown", () => {
  assert.equal(fixture.synthetic, false);
  assert.deepEqual(replay(fixture), { exactCandidateCI: true, mergedToIntendedBase: true });
  assert.equal(fixture.human_review, null);
  assert.equal(fixture.criterion_acceptance, null);
  assert.notEqual(fixture.merge.merge_sha, fixture.candidate.head_sha);
});

test("a passing check for another candidate cannot verify the selected one", () => {
  const check = { ...fixture.check, head_sha: fixture.merge.merge_sha };
  assert.deepEqual(replay({ ...fixture, check }), {
    exactCandidateCI: false,
    mergedToIntendedBase: true,
  });
});

test("a failed or missing required job does not inherit a successful merge", () => {
  for (const check of [null, { ...fixture.check, conclusion: "failure" }]) {
    assert.deepEqual(replay({ ...fixture, check }), {
      exactCandidateCI: false,
      mergedToIntendedBase: true,
    });
  }
});

test("the same candidate merged to a different base is not the intended merge", () => {
  const merge = { ...fixture.merge, base_ref: "other" };
  assert.deepEqual(replay({ ...fixture, merge }), {
    exactCandidateCI: true,
    mergedToIntendedBase: false,
  });
});
