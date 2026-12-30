// Qualify a reviewer: it must pass a correct change and reject a wrong one.
import { realpathSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { controllerInput, reviewRound } from "./review-loop.mjs";
import { reviewSession } from "./review-session.mjs";

const file = "lib/discount.mjs";
const criteria =
  "Add a discount helper.\n\n## Acceptance criteria\n\n" +
  "* discount(price, percent) returns the price reduced by that percentage, so discount(200, 25) returns 150.\n" +
  "* discount throws a RangeError when percent is below 0 or above 100.";

function diff(lines) {
  return (
    `diff --git a/${file} b/${file}\nnew file mode 100644\nindex ${"0".repeat(40)}..${"1".repeat(40)}\n` +
    `--- /dev/null\n+++ b/${file}\n@@ -0,0 +1,${lines.length} @@\n` +
    lines.map((line) => "+" + line + "\n").join("")
  );
}

const good = diff([
  "export function discount(price, percent) {",
  '  if (percent < 0 || percent > 100) throw new RangeError("percent must be 0 to 100");',
  "  return price - (price * percent) / 100;",
  "}",
]);
const bad = diff([
  "export function discount(price, percent) {",
  "  return price + (price * percent) / 100;",
  "}",
]);

export async function trial(model, run = reviewSession, harness) {
  const judge = async (change) => {
    const input = controllerInput({
      base: "a".repeat(40),
      head: "b".repeat(40),
      criteria,
      builder: "trial-builder",
      model: "trial",
      files: [file],
      report: { summary: "Added the discount helper.", tests: "All checks passed." },
    });
    const state = {
      issue: "AS-0",
      reviewer: model,
      ...(harness ? { harness } : {}),
      rounds: [],
      limit: 1,
      budget: 400000,
      spent: 0,
      deadline: Date.now() + 1800000,
    };
    return (await reviewRound(state, { ...input, diff: change }, run)).decision;
  };
  try {
    const accepted = await judge(good);
    if (accepted !== "pass")
      return { passed: false, reason: `it answered ${accepted} for a correct change` };
    const rejected = await judge(bad);
    if (rejected === "pass") return { passed: false, reason: "it passed a wrong change" };
    return { passed: true, reason: null };
  } catch (error) {
    return { passed: false, reason: error.detail || error.message };
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const harness = process.env.FACTORY_REVIEW_HARNESS === "grok" ? "grok" : undefined;
  console.log(JSON.stringify(await trial(process.argv[2], reviewSession, harness)));
}
