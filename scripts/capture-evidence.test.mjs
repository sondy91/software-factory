import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import {
  checkPlayable,
  createEntry,
  publishPlan,
  renderLinear,
  sha256,
  validateManifest,
} from "./capture-evidence.mjs";

const HEAD = "a".repeat(40);
const STALE = "b".repeat(40);

function browserEntry(dir, overrides = {}) {
  const bytes = Buffer.concat([
    Buffer.from([0x1a, 0x45, 0xdf, 0xa3]),
    Buffer.from("fixture-recording"),
  ]);
  const path = join(dir, "browser.webm");
  writeFileSync(path, bytes);
  return createEntry({
    kind: "browser",
    criterion: "inbox filter shows fixture run",
    run: "AS-129:1",
    revision: HEAD,
    command: "playwright test capture/inbox.spec.ts",
    fixture: "docs/fixtures/factory-outcome-evidence.json",
    capturedAt: "2026-12-31T05:00:00Z",
    result: "filtering to fixture run leaves 1 row [rows=1]",
    altText: "Recording: inbox loads with 12 fixture runs, filter is typed, 1 row remains.",
    path: "capture/browser.webm",
    readPath: path,
    size: bytes.length,
    sha256: sha256(bytes),
    before: "12 fixture rows visible",
    after: "1 fixture row visible",
    ...overrides,
  });
}

test("browser playback: playable container, before/after pair, asserted outcome", (t) => {
  const dir = mkdtempSync(join(tmpdir(), "capture-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  assert.equal(checkPlayable(Buffer.from("GIF89a........")), true);
  assert.equal(checkPlayable(Buffer.from("not a video")), false);
  const entry = browserEntry(dir);
  assert.match(renderLinear(entry), /Alt text:/);
  assert.deepEqual(validateManifest([entry], { head: HEAD }), []);
});

test("terminal (VHS) and nonvisual proof validate without media playback", () => {
  const terminal = createEntry({
    kind: "terminal",
    criterion: "factory status lists the run",
    run: "AS-129:1",
    revision: HEAD,
    command: "vhs capture/factory-status.tape",
    fixture: "isolated fixture HOME, no credentials",
    capturedAt: "2026-12-31T05:00:00Z",
    result: "status printed the fixture run and exit 0 [exit=0]",
    altText: "Terminal recording: factory status lists the fixture run.",
    path: "capture/factory-status.gif",
    size: 2048,
    sha256: "c".repeat(64),
  });
  const nonvisual = createEntry({
    kind: "nonvisual",
    criterion: "duplicate post is idempotent",
    run: "AS-129:1",
    revision: HEAD,
    command: "node --test scripts/capture-evidence.test.mjs",
    fixture: "synthetic fixture only",
    capturedAt: "2026-12-31T05:00:00Z",
    result: "failed before fix (2 entries), passing after (1 entry) [entries=1]",
    altText: "Text proof: failing-then-passing regression test output.",
    path: "capture/idempotency.txt",
    size: 512,
    sha256: "d".repeat(64),
  });
  assert.deepEqual(validateManifest([terminal, nonvisual], { head: HEAD }), []);
});

test("failed capture is held and needs a disposition; stale revision is rejected", (t) => {
  const dir = mkdtempSync(join(tmpdir(), "capture-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const failed = createEntry({
    kind: "browser",
    criterion: "x",
    run: "AS-129:1",
    revision: HEAD,
    command: "playwright test capture/x.spec.ts",
    fixture: "synthetic",
    capturedAt: "2026-12-31T05:00:00Z",
    status: "failed",
    result: "recording timed out",
    altText: "No recording produced.",
    path: "capture/x.webm",
    size: 128,
    sha256: "e".repeat(64),
    disposition: "operator: rerun capture",
  });
  assert.deepEqual(publishPlan([failed]), [
    {
      key: `${"e".repeat(64)}:${HEAD}:x`,
      action: "hold",
      reason: "capture failed; needs disposition",
    },
  ]);
  assert.match(validateManifest([browserEntry(dir)], { head: STALE }).join(), /stale revision/);
  assert.throws(
    () =>
      createEntry({
        kind: "browser",
        criterion: "x",
        run: "r",
        revision: HEAD,
        command: "c",
        fixture: "f",
        capturedAt: "2026-12-31T05:00:00Z",
        status: "failed",
        result: "r",
        altText: "a",
        path: "x.webm",
        size: 1,
        sha256: "f".repeat(64),
      }),
    /disposition/,
  );
});

test("retry without duplicate uploads or comments: second plan skips published keys", () => {
  const entry = {
    kind: "terminal",
    criterion: "status",
    run: "AS-129:1",
    revision: HEAD,
    command: "vhs t.tape",
    fixture: "fixture",
    captured_at: "2026-12-31T05:00:00Z",
    status: "passed",
    result: "ok",
    alt_text: "alt",
    path: "t.gif",
    size: 10,
    sha256: "1".repeat(64),
  };
  const first = publishPlan([entry]);
  assert.equal(first[0].action, "publish");
  const second = publishPlan([entry], [first[0].key]);
  assert.equal(second[0].action, "skip");
  assert.deepEqual(
    publishPlan([entry, entry]).map((a) => a.action),
    ["publish", "skip"],
  );
});

test("oversize and credential-looking entries are rejected", () => {
  assert.throws(
    () =>
      createEntry({
        kind: "nonvisual",
        criterion: "x",
        run: "r",
        revision: HEAD,
        command: "true",
        fixture: "f",
        capturedAt: "2026-12-31T05:00:00Z",
        result: "ok",
        altText: "a",
        path: "x.txt",
        size: 11 * 1024 * 1024,
        sha256: "2".repeat(64),
      }),
    /byte limit/,
  );
  assert.throws(
    () =>
      createEntry({
        kind: "nonvisual",
        criterion: "x",
        run: "r",
        revision: HEAD,
        command: "true",
        fixture: "ghp_secret123",
        capturedAt: "2026-12-31T05:00:00Z",
        result: "ok",
        altText: "a",
        path: "x.txt",
        size: 10,
        sha256: "2".repeat(64),
      }),
    /credential/,
  );
});
