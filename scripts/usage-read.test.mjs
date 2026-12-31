import assert from "node:assert/strict";
import test from "node:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { codexReading, readCodex } from "./usage-read.mjs";

const result = {
  ordinaryUsageAllowed: true,
  rateLimits: {
    primary: { usedPercent: 40, resetsAt: 2000 },
    secondary: { usedPercent: 10, resetsAt: 3000 },
    rateLimitReachedType: null,
  },
};

test("Codex windows and exhaustion are normalized", () => {
  assert.deepEqual(codexReading(result), {
    windows: [
      { used: 40, resets_at: 2000 },
      { used: 10, resets_at: 3000 },
    ],
    exhausted: false,
  });
  assert.equal(codexReading({ ...result, ordinaryUsageAllowed: false }).exhausted, true);
  const timed = { primary: { usedPercent: 5, resetsAt: 2000, windowDurationMins: 300 } };
  assert.equal(codexReading({ rateLimits: timed }).windows[0].minutes, 300);
  assert.ok(codexReading({}).error);
  assert.ok(codexReading({ rateLimits: { primary: null } }).error);
  assert.ok(codexReading({ rateLimits: { primary: { usedPercent: 5, resetsAt: null } } }).error);
});

test("the reader speaks the app server protocol and reports failures", async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "usage-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const fake = (body) => {
    const bin = join(dir, "codex");
    writeFileSync(
      bin,
      `#!${process.execPath}
if (process.env.LINEAR_API_KEY) process.exit(9);
require("node:readline").createInterface({ input: process.stdin }).on("line", (line) => {
  const m = JSON.parse(line);
  const reply = (v) => console.log(JSON.stringify({ id: m.id, ...v }));
  if (m.method === "initialize") reply({ result: {} });
  if (m.method === "account/rateLimits/read") { ${body} }
});`,
      { mode: 0o700 },
    );
    return readCodex({
      bin,
      timeout: 3000,
      env: { PATH: process.env.PATH, CODEX_HOME: dir, LINEAR_API_KEY: "hidden" },
    });
  };
  assert.equal((await fake(`reply({ result: ${JSON.stringify(result)} });`)).windows.length, 2);
  assert.match((await fake(`reply({ error: {} });`)).error, /could not read/);
  assert.match((await fake(`process.exit(1);`)).error, /exited/);
  assert.match((await readCodex({ env: {} })).error, /CODEX_HOME/);
});
