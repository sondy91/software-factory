// Capture-evidence manifest: records, validates and de-duplicates review proof.
// Kept separate from the review loop (review-loop.mjs) on purpose: capture only
// produces a manifest; review consumes it. Media never enters Git; the
// controller is the only publisher. No external dependencies.
import { createHash } from "node:crypto";
import fs from "node:fs";
import { pathToFileURL } from "node:url";

export const LIMITS = {
  maxArtifactBytes: 10 * 1024 * 1024,
  maxTotalBytes: 25 * 1024 * 1024,
  retentionDays: 30,
};
export const KINDS = ["browser", "terminal", "nonvisual"];
const SHA = /^[0-9a-f]{40}$/;
const SECRET = /\b(?:ghp|gho|sk-|LINEAR_API_KEY|BEGIN [A-Z ]*PRIVATE KEY)[^\s]*/i;

export const sha256 = (buffer) => createHash("sha256").update(buffer).digest("hex");

export function checkPlayable(buffer) {
  if (!Buffer.isBuffer(buffer) || buffer.length < 12) return false;
  const head = buffer.subarray(0, 12);
  // WebM/Matroska EBML, MP4 ftyp, GIF87a/GIF89a.
  return (
    (head[0] === 0x1a && head[1] === 0x45 && head[2] === 0xdf && head[3] === 0xa3) ||
    head.subarray(4, 8).toString("ascii") === "ftyp" ||
    head.subarray(0, 6).toString("ascii") === "GIF87a" ||
    head.subarray(0, 6).toString("ascii") === "GIF89a"
  );
}

export function createEntry(fields) {
  const entry = {
    id: `${fields.kind}:${fields.criterion}:${fields.revision.slice(0, 8)}`,
    kind: fields.kind,
    criterion: fields.criterion,
    run: fields.run,
    revision: fields.revision,
    command: fields.command,
    fixture: fields.fixture,
    captured_at: fields.capturedAt,
    status: fields.status ?? "passed",
    result: fields.result,
    alt_text: fields.altText,
    path: fields.path,
    size: fields.size,
    sha256: fields.sha256,
    ...(fields.before ? { before: fields.before } : {}),
    ...(fields.after ? { after: fields.after } : {}),
    ...(fields.disposition ? { disposition: fields.disposition } : {}),
  };
  const errors = validateEntry(entry, {
    readFile: fields.readFile,
    localPath: fields.readPath,
    verifyBytes: true,
  });
  if (errors.length) throw new Error(`Invalid capture entry: ${errors.join("; ")}`);
  return entry;
}

export function validateEntry(
  entry,
  { readFile = (p) => fs.readFileSync(p), localPath, verifyBytes = false } = {},
) {
  const errors = [];
  if (!KINDS.includes(entry?.kind)) errors.push("kind must be browser, terminal, or nonvisual");
  if (!entry?.criterion || typeof entry.criterion !== "string")
    errors.push("criterion is required");
  if (!entry?.run || typeof entry.run !== "string") errors.push("run is required");
  if (!SHA.test(entry?.revision ?? "")) errors.push("revision must be a full 40-hex SHA");
  if (!entry?.command) errors.push("command is required");
  if (!entry?.fixture) errors.push("fixture is required");
  if (Number.isNaN(Date.parse(entry?.captured_at ?? "")))
    errors.push("captured_at must be an ISO timestamp");
  if (!["passed", "failed"].includes(entry?.status)) errors.push("status must be passed or failed");
  if (!entry?.result) errors.push("result is required");
  if (!entry?.alt_text) errors.push("alt_text is required (text alternative for Linear)");
  if (!entry?.path || entry.path.startsWith("/") || entry.path.includes(".."))
    errors.push("path must be a relative artifact path outside Git");
  if (!Number.isInteger(entry?.size) || entry.size <= 0)
    errors.push("size must be a positive byte count");
  else if (entry.size > LIMITS.maxArtifactBytes)
    errors.push(`size exceeds ${LIMITS.maxArtifactBytes} byte limit`);
  if (!/^[0-9a-f]{64}$/.test(entry?.sha256 ?? ""))
    errors.push("sha256 must be a lowercase hex digest");
  for (const [key, value] of Object.entries(entry ?? {})) {
    if (typeof value === "string" && SECRET.test(value))
      errors.push(`field ${key} looks like a credential`);
  }
  if (
    verifyBytes &&
    entry?.kind === "browser" &&
    entry?.status === "passed" &&
    entry?.path &&
    entry?.size
  ) {
    try {
      const bytes = readFile(localPath ?? entry.path);
      if (!checkPlayable(bytes))
        errors.push("browser artifact is not a playable WebM, MP4, or GIF container");
      if (bytes.length !== entry.size) errors.push("size does not match artifact bytes");
      if (sha256(bytes) !== entry.sha256) errors.push("sha256 does not match artifact bytes");
    } catch {
      errors.push("browser artifact could not be read");
    }
  }
  if (entry?.status === "failed" && !entry?.disposition)
    errors.push("failed capture requires an operator disposition or equivalent verified proof");
  return errors;
}

export function validateManifest(entries, { head, ...opts } = {}) {
  const errors = [];
  let total = 0;
  for (const entry of entries ?? []) {
    errors.push(...validateEntry(entry, opts).map((e) => `${entry?.id ?? "entry"}: ${e}`));
    total += Number.isInteger(entry?.size) ? entry.size : 0;
    if (head && entry?.revision !== head)
      errors.push(`${entry?.id}: stale revision ${entry.revision} (current head ${head})`);
  }
  if (total > LIMITS.maxTotalBytes)
    errors.push(`total size ${total} exceeds ${LIMITS.maxTotalBytes} byte limit`);
  return errors;
}

const publishKey = (entry) => `${entry.sha256}:${entry.revision}:${entry.criterion}`;

// Idempotent publish plan: retrying after an upload/comment returns "skip"
// for keys already in the ledger, so no duplicate upload or comment occurs.
export function publishPlan(entries, ledger = []) {
  const seen = new Set(ledger);
  const actions = [];
  for (const entry of entries ?? []) {
    const key = publishKey(entry);
    if (entry.status !== "passed") {
      actions.push({ key, action: "hold", reason: "capture failed; needs disposition" });
      continue;
    }
    if (seen.has(key)) {
      actions.push({ key, action: "skip", reason: "already published" });
      continue;
    }
    seen.add(key);
    actions.push({ key, action: "publish", entry });
  }
  return actions;
}

export function renderLinear(entry) {
  return [
    `Evidence for: ${entry.criterion}`,
    `Run: ${entry.run} · Revision: ${entry.revision} · Captured: ${entry.captured_at}`,
    `Command: \`${entry.command}\` · Fixture: ${entry.fixture} · Result: ${entry.result}`,
    entry.before ? `Before: ${entry.before}` : null,
    entry.after ? `After: ${entry.after}` : null,
    `Alt text: ${entry.alt_text}`,
    `Artifact: ${entry.path} (${entry.size} bytes, sha256 ${entry.sha256}) — retention ${LIMITS.retentionDays} days.`,
  ]
    .filter(Boolean)
    .join("\n");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, file, flag, head] = process.argv.slice(2);
  const manifest = JSON.parse(fs.readFileSync(file, "utf8"));
  if (mode === "validate") {
    const errors = validateManifest(manifest, flag === "--head" ? { head } : {});
    console.log(
      JSON.stringify(
        errors.length ? { error: errors.join("; ") } : { ok: true, entries: manifest.length },
      ),
    );
    if (errors.length) process.exitCode = 1;
  } else if (mode === "plan") {
    console.log(JSON.stringify(publishPlan(manifest), null, 2));
  } else {
    console.error(
      "Usage: capture-evidence.mjs validate <manifest.json> [--head <sha>] | plan <manifest.json>",
    );
    process.exitCode = 1;
  }
}
