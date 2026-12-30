import assert from "node:assert/strict";
import test from "node:test";
import { trial } from "./review-trial.mjs";

const reviewer =
  (judge) =>
  ({ packet, model }) => {
    const ok = judge(packet.diff.includes("RangeError"));
    return {
      session: "s",
      model,
      tokens: 10,
      report: {
        verdict: ok ? "pass" : "repair",
        summary: "Reviewed the discount helper.",
        assessments: [
          {
            number: 1,
            verified: ok,
            file: "lib/discount.mjs",
            basis: "The return statement computes the reduced price from the percentage.",
          },
          {
            number: 2,
            verified: ok,
            file: "lib/discount.mjs",
            basis: "The guard clause covers percentages outside the allowed range.",
          },
        ],
        findings: [],
        resolved: [],
      },
    };
  };

test("the trial requires a reviewer that tells right from wrong", async () => {
  assert.deepEqual(
    await trial(
      "m",
      reviewer((good) => good),
    ),
    { passed: true, reason: null },
  );
  assert.match(
    (
      await trial(
        "m",
        reviewer(() => true),
      )
    ).reason,
    /wrong change/,
  );
  assert.match(
    (
      await trial(
        "m",
        reviewer(() => false),
      )
    ).reason,
    /correct change/,
  );
  const broken = await trial("m", () => {
    throw Error("offline");
  });
  assert.deepEqual(broken, { passed: false, reason: "offline" });
});
