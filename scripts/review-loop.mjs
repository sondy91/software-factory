import { createHash, randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync, renameSync, mkdirSync, rmdirSync, existsSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { impacts, reviewSession, severities } from "./review-session.mjs";

const digest = (value) => createHash("sha256").update(JSON.stringify(value)).digest("hex");
const sha = /^[a-f0-9]{40}$/;
function requireThat(ok, msg) {
  if (!ok) throw Error(msg);
}
const credential = /bearer |(?:gh[pousr]_|github_pat_|lin_api_|\bsk-|PRIVATE KEY)/i;
const embeddedCredentials =
  /[a-z][a-z0-9+.-]*:\/\/[^\s/?#@]+@(?!(?:127\.0\.0\.1|localhost|\[::1\])(?::|\/|$))/i;
const httpCredentials =
  /\b(?:curl|wget)\b[^\r\n&|;]*?(?:[\s"']-(?:[a-zA-Z]*[buUHpxK]|-user(?:name)?|-proxy-user|-oauth2-bearer|-cookie|-header|-config|-netrc)|:\/\/[^\s/]+@)/i;
const privateArgument =
  /(?:^[+-]?|[\s"'=])(?:--?[\w-]*(?:password|passwd|token|secret|key|authorization|auth|credentials?)|(?:curl|wget)\s+-[pu])(?:\s|=|["'])/im;
const privateContent =
  /(?:api[_ -]?key|access[_ -]?token|auth[_ -]?token|password|passwd|secret|token|authorization)["']?\s*[:=]|\b(?:user|assistant|system|developer|transcript)\s*:|<\|(?:im_start|assistant|user)\|>/i;
// Negative tests deliberately assert that credential-looking fixtures are
// rejected or stripped. Their sentinel values are not secrets; a real
// credential in the same shape still holds the run for manual review.
const sentinelValue =
  /^(?:no|yes|true|false|none|test|local|hosted|all|dummy|fake|example|placeholder|redacted|controller_only|harness_sandbox_default)$/i;
const sentinelMarker = /must[_-]?not|dummy|fake|example|placeholder|redacted|not[_-]?a[_-]?real/i;
function withoutFixtures(value) {
  return value
    .split("\n")
    .filter((line) => {
      const m = line.match(
        /["'](?:[\w.-]*)(?:password|passwd|token|secret|api[_-]?key|authorization|credentials?|access[_-]?key(?:[_-]?id)?)["']\s*(?:=>|=|:)\s*["']([^"'\n]*)["']/i,
      );
      return !m || !(sentinelValue.test(m[1]) || sentinelMarker.test(m[1]));
    })
    .join("\n");
}
// Apply the same boundary to raw patches, criteria and every free-text field.
function sensitiveRecord(value) {
  const normalized = withoutFixtures(value.replace(/\\+(?=["'])/g, "").replace(/\n[+ -]/g, "\n"));
  if (/\b(?:set[-_ ]?)?cookie[s]?["']?\s*[:=]|(?:^|\s)--cookie(?:-jar)?(?:=|\s)/im.test(normalized))
    return true;
  if (
    /["'](?:[\w.-]*)(?:password|passwd|token|secret|api[_-]?key|authorization|credentials?|access[_-]?key(?:[_-]?id)?)["']\s*[:=]/i.test(
      normalized,
    )
  )
    return true;
  return /(?:access|secret|private|signing|client)[_ -]?(?:access[_ -]?)?key(?:[_ -]?id)?["']?\s*[:=]|["']role["']\s*:\s*["'](?:user|system|assistant|developer|tool|function)["']|["'](?:messages|conversation|transcript)["']\s*:\s*\[/i.test(
    normalized,
  );
}
function screenedForms(value, unsafe) {
  // Check physical lines and logical shell lines without modifying the transmitted payload.
  const stripped = value.replace(/\r?\n[+ -]/g, "\n");
  return [value, stripped].some(
    (source) => unsafe(source) || unsafe(source.replace(/\\[ \t]*\r?\n/g, "")),
  );
}
export function sensitiveDiff(diff) {
  return screenedForms(diff, unsafePatch);
}
function unsafePatch(diff) {
  // Inspect the actual diff including context and removals. Never redact a reviewed patch.
  const clean = withoutFixtures(diff);
  return (
    sensitiveRecord(diff) ||
    embeddedCredentials.test(diff) ||
    httpCredentials.test(diff) ||
    privateArgument.test(diff) ||
    /\b(?:user|assistant|system|developer|transcript)\s*:|<\|(?:im_start|user|assistant)\|>/i.test(
      diff,
    ) ||
    /(?<![-\/])(?:password|passwd|token|secret|api[_-]?key|authorization)["']?\s*[:=]\s*(?![=>/\-]|\$\()(?![A-Za-z_][\w]*\s*->)(?:["'\x60](?!(?:\$|process\.env\.))[^"'\x60\s]+|(?!(?:process\.env\.[A-Z_]+|token|\$[A-Z_][A-Z0-9_]*|\$\{[^}]+\})\s*[,;}]|[a-z_]\w*\(\w*\)\.token\s*$|:crypto\.hash\(|controllerWriteKey\()[^\s"'\x60]+)/im.test(
      clean.replace(/\n[+ -]/g, "\n"),
    ) ||
    /(?:gh[pousr]_|github_pat_|lin_api_|\bsk-)(?![^\n]*?(?:must[_-]?not|dummy|fake|example|placeholder|redacted|not[_-]?a[_-]?real))[a-z0-9_-]{12,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|bearer\s+[a-z0-9._-]{6,}/im.test(
      clean,
    )
  );
}
function exactFields(value, fields) {
  return (
    value &&
    typeof value === "object" &&
    !Array.isArray(value) &&
    Object.keys(value).sort().join(" ") === fields.split(" ").sort().join(" ") &&
    fields.split(" ").every((k) => Object.hasOwn(value, k))
  );
}
function text(value, field = "reviewer text") {
  requireThat(
    typeof value === "string" &&
      value.trim() &&
      value.length <= 1200 &&
      !sensitiveRecord(value) &&
      !privateContent.test(value) &&
      !embeddedCredentials.test(value) &&
      !httpCredentials.test(value) &&
      !privateArgument.test(value) &&
      !credential.test(value) &&
      !/[\x00-\x1f]|https?:|@|!\[|\]\(/i.test(value),
    "Unsafe or missing " + field,
  );
  return value;
}

function sameFinding(a, b) {
  return a.problem === b.problem && a.location === b.location;
}
// Old reports lack impact. Keep their original policy, especially for moderate findings.
export function blocks(f) {
  if (f.severity === "low") return f.impact === "defect";
  return (
    f.severity !== "moderate" ||
    !["maintainability", "defensive", "unlikely-edge"].includes(f.impact)
  );
}
function priority(f) {
  return severities.indexOf(f.severity) + (blocks(f) ? 0 : severities.length);
}
export function decide(report, previous = []) {
  requireThat(
    exactFields(report, "verdict summary assessments findings resolved") &&
      ["pass", "repair", "hold"].includes(report.verdict) &&
      Array.isArray(report.findings) &&
      Array.isArray(report.resolved),
    "Invalid verdict",
  );
  text(report.summary);
  const seen = new Set();
  for (const f of report.findings) {
    requireThat(
      (exactFields(f, "id severity location problem fix verify") ||
        (exactFields(f, "id severity impact location problem fix verify") &&
          impacts.includes(f.impact))) &&
        typeof f.id === "string" &&
        /^F[1-9]\d*$/.test(f.id) &&
        !seen.has(f.id) &&
        severities.includes(f.severity),
      "Invalid finding",
    );
    seen.add(f.id);
    [f.location, f.problem, f.fix, f.verify].forEach((value) => text(value));
  }
  const old = previous.at(-1)?.findings ?? [];
  for (const id of report.resolved) {
    requireThat(
      typeof id === "string" &&
        !seen.has(id) &&
        previous.some((r) => r.findings.some((f) => f.id === id)),
      "Unknown or conflicting resolution",
    );
    seen.add(id);
  }
  for (const f of old) {
    requireThat(seen.has(f.id), "Prior finding omitted");
    const current = report.findings.find((x) => x.id === f.id);
    requireThat(!current || sameFinding(f, current), "Changed finding identity");
    requireThat(!(current && blocks(f) && !blocks(current)), "Unverified downgrade");
  }
  for (const f of report.findings)
    requireThat(!previous.some((r) => r.resolved.includes(f.id)), "Reused resolved ID");
  report.findings.sort((a, b) => priority(a) - priority(b));
  if (report.verdict === "hold") return "hold";
  if (report.findings.some(blocks)) return "repair";
  return report.verdict === "pass" ? "pass" : "hold";
}

// Require a named observable (file, assertion, control or state) in the steps and result.
// The independent reviewer still judges whether the observation proves the criterion.
function measurement(value) {
  const match = /\[([a-z][a-z0-9_.-]{2,60})=([a-z0-9_.:/-]{1,100})\]$/i.exec(text(value));
  if (!match || /^(?:ok|green|passed|success|succeeded|works?|verified|expected)$/i.test(match[2]))
    return null;
  return match;
}
const lifecycleStates = [
  "hold",
  "repair",
  "pass",
  "pending",
  "stopped",
  "running",
  "ready",
  "absent",
  "present",
  "retained",
  "removed",
  "blocked",
  "denied",
  "allowed",
  "draft",
  "merged",
  "closed",
  "open",
];
function hasObservation(entry) {
  try {
    const target = text(entry.target);
    const expected = measurement(entry.expected);
    const observed = measurement(entry.result);
    if (!expected || !observed || expected[1] !== observed[1]) return false;
    // The prose must describe the measured property independently of the annotation.
    const property = observed[1].split(".").at(-1).toLowerCase();
    if (
      !observed[1].includes(".") ||
      ![expected, observed].every(([, , value]) =>
        [
          "entry",
          "entries",
          "count",
          "exit",
          "bytes",
          "rows",
          "writes",
          "attempts",
          "files",
        ].includes(property)
          ? /^\d+$/.test(value)
          : property === "state"
            ? lifecycleStates.includes(value)
            : ["id", "content", "path", "revision"].includes(property) &&
              /^[a-z0-9][a-z0-9_./:-]+$/i.test(value) &&
              [entry.expected, entry.result].every((v) =>
                v.split("[")[0].toLowerCase().includes(value.toLowerCase()),
              ),
      ) ||
      ![entry.expected, entry.result, entry.workflow ?? entry.response].every((value) =>
        text(value)
          .split("[")[0]
          .replace(target, "")
          .toLowerCase()
          .split(/[^a-z0-9_-]+/)
          .includes(property),
      )
    )
      return false;
    if (![entry.expected, entry.result].every((statement) => associatedValue(statement, entry)))
      return false;
    if (entry.workflow !== undefined) {
      const stimulus = measurement(entry.workflow);
      if (
        !stimulus ||
        stimulus[1] === expected[1] ||
        !stimulus[1].includes(".") ||
        !entry.workflow
          .split("[")[0]
          .toLowerCase()
          .split(/[^a-z0-9_-]+/)
          .includes(stimulus[1].split(".").at(-1).toLowerCase())
      )
        return false;
    }
    if (entry.response !== undefined && !entry.dispute && expected[0] !== observed[0]) return false;
    if (
      entry.response !== undefined &&
      (!text(entry.response).includes(observed[1]) || !entry.response.includes(target))
    )
      return false;
    return (
      /^(?=.{4,120}$)(?=.*[._/#:-])[A-Za-z0-9][A-Za-z0-9._/#:-]*$/.test(target) &&
      [entry.expected, entry.result, entry.workflow ?? entry.response].every(
        (value) => text(value).split("[")[0].replace(target, "").trim().length >= 12,
      ) &&
      distinctKey(entry.expected) !== distinctKey(entry.result) &&
      text(entry.workflow ?? entry.response).includes(target) &&
      text(entry.result).includes(target) &&
      text(entry.expected).includes(target)
    );
  } catch {
    return false;
  }
}
function evidenceKey(entries) {
  return digest(
    entries.map(({ target, check, workflow, result }) =>
      [target, check, workflow, result].map((value) =>
        value.toLowerCase().replace(/[^a-z0-9]/g, ""),
      ),
    ),
  );
}
function preservesIdentity(criterion) {
  const words = criterion.toLowerCase().replace(/[_-]/g, " ");
  return (
    /\b(?:ids?|identifiers?|identity|identities|uuid|guid)\b/.test(words) &&
    /\b(?:original|same|unchanged|consistent|stable|preserv\w*|retain\w*|keep\w*|kept|reuse\w*|persist\w*|maintain\w*|never change|not change|without changing)\b/.test(
      words,
    )
  );
}
function comparisonText(basis, entry) {
  return basis
    .replaceAll(entry.target, " ")
    .replace(/\[[^\]]*\]/g, " ")
    .trim();
}
const numberWords = [
  "zero",
  "one",
  "two",
  "three",
  "four",
  "five",
  "six",
  "seven",
  "eight",
  "nine",
  "ten",
];

function exactIdentity(statement, entry, value) {
  const prose = comparisonText(statement, entry);
  const ids = Array.from(
    prose.matchAll(
      /\b(?:id|identifier|uuid|guid)\b(?:\s+(?:is|was|equals|to))?\s*[:=]?\s+([a-z0-9_-]*\d[a-z0-9_-]*)\b/gi,
    ),
    (m) => m[1],
  );
  // A second distinct literal is ambiguous even if only the first is labelled.
  const literals = prose.match(/\b(?=[a-z0-9_-]*[a-z])(?=[a-z0-9_-]*\d)[a-z0-9_-]+\b/gi) ?? [];
  return ids.length > 0 && [...ids, ...literals].every((id) => id === value);
}
function associatedValue(statement, entry) {
  const [, key, value] = measurement(statement === entry.expected ? entry.expected : entry.result);
  const property = key.split(".").at(-1).toLowerCase();
  if (property === "id") return exactIdentity(statement, entry, value);
  if (property === "state") {
    const prose = comparisonText(statement, entry).toLowerCase();
    const states = prose.split(/[^a-z]+/).filter((word) => lifecycleStates.includes(word));
    return states.length > 0 && states.every((word) => word === value);
  }
  if (
    !["entry", "entries", "count", "exit", "bytes", "rows", "writes", "attempts", "files"].includes(
      property,
    )
  )
    return true;
  const names = ["entry", "entries"].includes(property)
    ? "entr(?:y|ies)"
    : property.replace(/s$/, "") + "s?";
  // Consume the entire numeric expression before comparing it to the integer
  // annotation. A numerator, denominator or range endpoint alone is not evidence.
  const atom = "(?:[0-9]+(?:[.,][0-9]+)*|" + numberWords.join("|") + ")";
  const units = "entr(?:y|ies)|counts?|exits?|bytes?|rows?|writes?|attempts?|files?";
  // In "count of 0 and 2 attempts" the second number has its own unit.
  // Without that unit the two values share a property and are ambiguous.
  const coordinated = "and(?!\\s+" + atom + "\\s+(?:" + units + ")\\b)";
  const separator = "(?:\\s*[-+*/:–—]\\s*|\\s+(?:to|through|or|" + coordinated + ")\\s+)";
  const numeral = "([+.-]?" + atom + "(?:" + separator + atom + ")*%?)";
  const before = new RegExp("(?<![\\w./+-])" + numeral + "\\s+(?:" + names + ")\\b", "gi");
  const after = new RegExp(
    "\\b(?:" + names + ")\\s*(?:\\b(?:is|was|of)\\b|=|:)\\s*" + numeral + "(?=$|[\\s.,;:!?)])",
    "gi",
  );
  const prose = comparisonText(statement, entry).toLowerCase();
  const shared = new RegExp(
    "(?<![\\w./+-])" + atom + "\\s+and\\s+" + atom + "\\s+(?:" + names + ")\\b",
    "gi",
  );
  // In "attempt count was 2 and 0 entries" only the second number counts entries.
  const labeled = new RegExp("\\b(?:" + units + ")\\s*(?:\\b(?:is|was|of)\\b|=|:)\\s*$", "i");
  for (const match of prose.matchAll(shared)) {
    if (!labeled.test(prose.slice(0, match.index))) return false;
  }
  const claims = [...prose.matchAll(before), ...prose.matchAll(after)];
  return claims.length > 0 && claims.every(([, n]) => n === value || n === numberWords[value]);
}
function explains(basis, entry, conditions) {
  const comparison = comparisonText(basis, entry);
  const [, key, value] = measurement(entry.result);
  const words = new Set(comparison.toLowerCase().split(/[^a-z0-9_-]+/));
  return (
    affirmative(comparison) &&
    associatedValue(basis, entry) &&
    covers(conditions, comparison) &&
    words.has(key.split(".").at(-1).toLowerCase()) &&
    (words.has(value.toLowerCase()) ||
      words.has(numberWords[value]) ||
      (value.length > 2 && comparison.includes(value)))
  );
}
function affirmative(basis) {
  return (
    /\bmatches\b/i.test(basis) &&
    !/\b(?:differ\w*|contradict\w*|conflict\w*|mismatch\w*|fail\w*|lack\w*|unverified|cannot|not|never|uncertain|inconclusive|insufficient|exceeds|falls short|doesn't|can't|couldn't)\b/i.test(
      basis,
    )
  );
}
function covers(conditions, statement) {
  const words = new Set(statement.toLowerCase().split(/[^a-z0-9_-]+/));
  return conditions.every(
    (terms) =>
      terms.length &&
      terms.filter((t) => words.has(t)).length >=
        Math.min(terms.length, Math.max(2, Math.ceil(terms.length / 3))) &&
      terms
        .filter((t) =>
          [
            "id",
            "identity",
            "identifier",
            "original",
            "revision",
            "count",
            "content",
            "path",
            "state",
          ].includes(t),
        )
        .every((t) => words.has(t)),
  );
}
function distinctKey(value) {
  return value.toLowerCase().replace(/[\d\s\W_]+/g, "");
}
function observedResult(value) {
  return (
    text(value).length >= 12 &&
    !/^(?:everything|all tests|checks?|tests?) (?:passed|worked|succeeded)\b/i.test(value) &&
    !/^(?:all )?(?:(?:tests?|checks?|workflow|criterion)\s*\d*\s*)?(?:passed|ok|success|verified|complete)(?:\s*\d+)?[.!]?$/i.test(
      value.trim(),
    )
  );
}
function validCheck(value, field) {
  return /^(?:[a-z0-9_-]+ +(?:--?\w|[a-z0-9_.-]+[/:.])|(?:workflow|fixture|test) +.{8})/i.test(
    text(value, field),
  );
}
// Compare critical counts first, then high, then moderate. Ignore optional polish.
function stalledRepairs(rounds, report) {
  const pair = rounds.slice(-2);
  if (pair.length !== 2 || pair.some((r) => r.decision !== "repair")) return false;
  function improved(before, after) {
    for (const severity of severities) {
      const count = (r) => r.findings.filter((f) => blocks(f) && f.severity === severity).length;
      const delta = count(after) - count(before);
      if (delta !== 0) return delta < 0;
    }
    return false;
  }
  const [first, second] = pair.map((r) => r.report);
  return !improved(first, second) && !improved(second, report);
}

export function acceptanceCriteria(criteria, diff) {
  requireThat(
    typeof criteria === "string",
    "Use a single acceptance list with indented continuation lines",
  );
  requireThat(
    !screenedForms(
      criteria,
      (value) =>
        sensitiveRecord(value) ||
        privateContent.test(value) ||
        embeddedCredentials.test(value) ||
        httpCredentials.test(value) ||
        privateArgument.test(value) ||
        credential.test(value),
    ),
    "Unsafe criterion text",
  );
  if (diff !== undefined)
    requireThat(!sensitiveDiff(diff), "Inspect sensitive candidate diff before review");
  const sections = criteria
    .replaceAll("\r\n", "\n")
    .split(/^(#{1,6})[ \t]+Acceptance criteria[ \t]*$/im);
  const ambiguous = "Use a single acceptance list with indented continuation lines";
  requireThat(sections.length === 3, ambiguous);
  const items = [];
  const conditions = [];
  for (const line of sections[2].split("\n")) {
    const heading = /^ {0,3}(#{1,6})(?:[ \t]|$)/.exec(line);
    if (heading) {
      if (heading[1].length <= sections[1].length) break;
      continue;
    }
    if (!line.trim()) continue;
    const bullet = /^ {0,3}(?:[-*+]|\d+[.)])\s+(\S.*)$/.exec(line);
    if (bullet) {
      items.push(bullet[1].trim());
      conditions.push([]);
    } else {
      requireThat(items.length && /^\s+\S/.test(line) && !/^\s*[-*+]\s/.test(line), ambiguous);
      items[items.length - 1] += " " + line.trim();
    }
    const terms = (bullet?.[1] ?? line).toLowerCase().match(/[a-z0-9_-]+/g) ?? [];
    const anchors = terms.filter(
      (t) =>
        ![
          "and",
          "then",
          "if",
          "it",
          "or",
          "the",
          "a",
          "an",
          "in",
          "to",
          "is",
          "be",
          "of",
          "must",
          "should",
          "with",
          "on",
          "for",
          "preserve",
          "retain",
          "test",
          "verify",
          "check",
          "confirm",
        ].includes(t),
    );
    conditions.at(-1).push(anchors);
  }
  return { items, conditions };
}

// --- Controller evidence ---
// The controller supplies facts it observed itself. The reviewer verifies each
// criterion against the diff and cites one changed file.

const controllerError = "Invalid controller evidence";
const changedFiles = (diff) =>
  Array.from(diff.matchAll(/^diff --git a\/(.+?) b\/\1$/gm), (match) => match[1]);

export function reviewableCriteria(criteria) {
  const { items } = acceptanceCriteria(criteria);
  requireThat(items.length > 0 && items.length <= 20, "Provide 1 to 20 acceptance criteria");
  return items;
}

// Automatic delivery reviews a run at most this many times (ADR 0010).
export const REPAIR_ROUNDS = 3;

// Untrusted worker text made safe to post.
export function claim(value, max = 1000) {
  try {
    return text(plain(value).slice(0, max));
  } catch {
    return "Withheld because it was empty or looked sensitive.";
  }
}

export function controllerInput({ base, head, criteria, builder, model, files, report }) {
  return {
    base,
    head,
    criteria,
    builder,
    model,
    evidence: reviewableCriteria(criteria).map((criterion) => ({ criterion })),
    controller: {
      files,
      ci: { check: "Repository quality", head, conclusion: "SUCCESS" },
      worker: { trust: "untrusted", summary: claim(report?.summary), tests: claim(report?.tests) },
    },
  };
}

// Remove formatting that the text screen rejects or that breaks a paragraph.
// Credential-like content is left in place so the screen still catches it.
function plain(value) {
  if (typeof value !== "string") return value;
  return value
    .replace(/[\x00-\x1f\x7f]+/g, " ")
    .replace(/\bhttps?:\/\//gi, "")
    .replace(/\b(https?):/gi, "$1")
    .replace(/@/g, " at ")
    .replace(/[`\\]/g, " ")
    .replace(/\]\(/g, "] (")
    .replace(/!\[/g, "[")
    .replace(/ {2,}/g, " ")
    .trim();
}

function plainReport(report) {
  if (!report || typeof report !== "object") return report;
  const copy = structuredClone(report);
  copy.summary = plain(copy.summary);
  if (typeof copy.summary === "string")
    copy.summary = copy.summary.replace(/^(?:[#>*+-]+|\d+[.)])\s*/, "") || copy.summary;
  for (const a of Array.isArray(copy.assessments) ? copy.assessments : [])
    if (a && typeof a === "object") a.basis = plain(a.basis);
  for (const f of Array.isArray(copy.findings) ? copy.findings : [])
    if (f && typeof f === "object")
      for (const key of ["location", "problem", "fix", "verify"]) f[key] = plain(f[key]);
  return copy;
}

function validController(controller, head) {
  return (
    exactFields(controller, "files ci worker") &&
    Array.isArray(controller.files) &&
    controller.files.length > 0 &&
    controller.files.every(
      (file) => typeof file === "string" && /^[a-zA-Z0-9_.\/ -]+$/.test(file),
    ) &&
    exactFields(controller.ci, "check head conclusion") &&
    controller.ci.check === "Repository quality" &&
    controller.ci.head === head &&
    controller.ci.conclusion === "SUCCESS" &&
    exactFields(controller.worker, "trust summary tests") &&
    controller.worker.trust === "untrusted"
  );
}

// A later controller round follows a repair verdict on an earlier commit.
function followsRepair(state, prev, { base, head, criteria }) {
  return (
    !prev ||
    (prev.controller !== undefined &&
      prev === state.rounds.at(-1) &&
      prev.decision === "repair" &&
      prev.base === base &&
      prev.head !== head &&
      prev.criteriaHash === digest(criteria) &&
      state.rounds.filter((r) => r.report).length < REPAIR_ROUNDS)
  );
}

// Keep carried findings stable in a later controller round. A finding keeps its
// identity and cannot lose its blocking status, and an omitted optional finding
// stays open. An omitted blocker still fails validation.
function carryFindings(report, previous) {
  if (!Array.isArray(report?.findings) || !Array.isArray(report.resolved)) return report;
  const old = new Map(previous.map((f) => [f.id, f]));
  const findings = report.findings.map((f) => {
    const before = old.get(f?.id);
    if (!before || !severities.includes(f.severity) || !impacts.includes(f.impact)) return f;
    const kept = { ...f, location: before.location, problem: before.problem };
    if (blocks(before) && !blocks(kept)) {
      kept.severity = before.severity;
      kept.impact = before.impact ?? "defect";
    }
    return kept;
  });
  const named = new Set([...findings.map((f) => f?.id), ...report.resolved]);
  for (const f of previous) if (!named.has(f.id) && !blocks(f)) findings.push({ ...f });
  return { ...report, findings };
}

function citedAssessment(a, controller) {
  return (
    exactFields(a, "number verified file basis") &&
    Number.isSafeInteger(a.number) &&
    typeof a.verified === "boolean" &&
    typeof a.file === "string" &&
    (controller.files.includes(a.file) || (!a.verified && a.file === "")) &&
    observedResult(a.basis) &&
    a.basis.trim().split(/\s+/).length >= 5
  );
}

export function reviewRound(state, input, run = reviewSession, now = Date.now) {
  const { base, head, criteria, evidence, builder, model, answers = {}, diff, controller } = input;
  const { rounds, deadline, limit, budget } = state;
  const prev = rounds.findLast((r) => r.report);
  requireThat(!state.stopped && !state.manualReconciliation, "Review paused");
  // Only completed reviews consume the round limit; transient reviewer
  // failures (timeout, provider error) must not burn review budget.
  requireThat(rounds.filter((r) => r.report).length < limit, "Review paused. Round limit reached");
  requireThat(now() < deadline, "Review paused. Deadline reached");
  requireThat(state.spent < budget, "Review paused. Token budget exhausted");
  requireThat(
    sha.test(base) && sha.test(head) && base !== head && diff.trim() && criteria.trim(),
    "Missing snapshot or criteria",
  );
  // Re-reviewing the same head repeatedly is a dispute loop, not a repair.
  // Require a new commit after five reported rounds on one head.
  let sameHead = 0;
  for (const r of [...rounds].reverse()) {
    if (!r.report) continue;
    if (r.head === head && r.base === base) sameHead++;
    else break;
  }
  requireThat(sameHead < 5, "Stalled. Commit a repair before re-review.");
  const { items, conditions } = acceptanceCriteria(criteria, diff);
  const count = items.length;
  requireThat(
    count && Array.isArray(evidence) && evidence.length === count,
    "Provide one result per acceptance criterion",
  );
  if (controller !== undefined) {
    requireThat(
      validController(controller, head) &&
        followsRepair(state, prev, { base, head, criteria }) &&
        !Object.keys(answers).length &&
        JSON.stringify(controller.files) === JSON.stringify(changedFiles(diff)) &&
        evidence.every(
          (entry, i) => exactFields(entry, "criterion") && entry.criterion === items[i],
        ),
      controllerError,
    );
    text(controller.worker.summary);
    text(controller.worker.tests);
  }
  const observed = new Set();
  const workflows = new Set();
  for (const [i, entry] of controller ? [] : evidence.entries()) {
    requireThat(
      exactFields(entry, "criterion workflow expected result check target") &&
        hasObservation(entry),
      "Include a criterion-specific action, expected behavior and observed result",
    );
    requireThat(
      typeof entry?.workflow === "string" &&
        entry.workflow.trim().length >= 16 &&
        !workflows.has(distinctKey(entry.workflow)),
      "Specify distinct reproduction steps for each criterion",
    );
    workflows.add(distinctKey(entry.workflow));
    requireThat(
      entry.criterion === items[i] &&
        validCheck(entry.check, "criterion check") &&
        observedResult(entry.result) &&
        text(entry.workflow).length >= 12 &&
        !observed.has(distinctKey(entry.result)),
      "Provide distinct observed results for each criterion",
    );
    requireThat(
      covers(conditions[i], entry.result) &&
        (!preservesIdentity(items[i]) ||
          (measurement(entry.result)[1].endsWith(".id") &&
            measurement(entry.workflow)[1].endsWith(".id") &&
            measurement(entry.workflow)[2] === measurement(entry.result)[2] &&
            /^(?=.*[0-9])[a-z0-9_-]{3,}$/i.test(measurement(entry.result)[2]) &&
            exactIdentity(entry.workflow, entry, measurement(entry.result)[2]))),
      "Verify every acceptance condition in the observation and assessment",
    );
    observed.add(distinctKey(entry.result));
  }
  text(builder, "builder identity");
  text(model, "builder model");
  const findings = prev?.report.findings ?? [];
  const disputes = [];
  for (const [id, reply] of Object.entries(answers)) {
    requireThat(
      findings.some((f) => f.id === id),
      "Unknown reply",
    );
    requireThat(
      exactFields(reply, "response dispute expected result check target") && hasObservation(reply),
      "Identify the affected location and record verification for each reply",
    );
    const { response, check, result, dispute } = reply ?? {};
    requireThat(
      typeof response === "string" &&
        !/^(?:fixed|resolved|addressed) (?:the |this )?(?:issue|bug|problem|finding)\b/i.test(
          response,
        ) &&
        typeof result === "string" &&
        typeof check === "string",
      "Provide a finding response, check and observed result",
    );
    requireThat(
      text(response).length >= 12 &&
        validCheck(check, "reply check") &&
        observedResult(result) &&
        typeof dispute === "boolean",
      "Provide a finding response, check and observed result",
    );
    if (dispute) disputes.push(id);
  }
  const blocking = findings.filter(blocks);
  // In controller mode the new commit is the reply, and the reviewer judges the diff.
  for (const f of controller ? [] : blocking)
    requireThat(answers[f.id], "Reply to each blocking finding");
  if (state.attempt)
    Object.assign(state.attempt, {
      builder,
      builderModel: model,
      answers,
      evidence,
      ...(controller ? { controller } : {}),
      criteriaHash: digest(criteria),
    });
  const renewed = state.continuations?.at(-1);
  const repeated = disputes.filter(
    (id) =>
      prev?.answers?.[id]?.dispute &&
      !(renewed?.after === rounds.length && renewed.adjudicated?.includes(id)),
  );
  if (repeated.length)
    throw Object.assign(Error("Repeated disagreement. Operator decision required"), { repeated });
  const criteriaChanged = prev && prev.criteriaHash !== digest(criteria);
  if (rounds.some((r) => r.report && r.head === head && r.base === base)) {
    requireThat(
      prev.head === head &&
        prev.base === base &&
        (blocking.length
          ? blocking.every((f) => disputes.includes(f.id))
          : (criteriaChanged && prev.decision === "pass") ||
            (prev.decision === "hold" &&
              state.continuations?.some((c) => c.after >= prev.number))) &&
        !rounds.some(
          (r) =>
            r.report &&
            r.head === head &&
            r.base === base &&
            (blocking.length || r.criteriaHash === digest(criteria)) &&
            (r.controller || evidenceKey(r.evidence) === evidenceKey(evidence)),
        ),
      "Already reviewed. Supply new evidence for disputes",
    );
  }
  const prior = rounds.map((r) => r.report).filter(Boolean);
  const priorRounds = rounds.filter((r) => r.report);
  for (const [i, report] of prior.entries()) {
    decide(report, prior.slice(0, i));
    for (const a of report.assessments) {
      requireThat(
        exactFields(
          a,
          priorRounds[i].controller ? "number verified file basis" : "number verified basis",
        ) &&
          Number.isSafeInteger(a.number) &&
          typeof a.verified === "boolean",
        "Invalid prior assessment",
      );
      text(a.basis);
    }
  }
  const packet = {
    issue: state.issue,
    base,
    head,
    criteria,
    evidence,
    ...(controller ? { controller } : {}),
    diff,
    answers,
    scope: "full",
    prior: prior.slice(-1),
    withheld: prev?.withheld ?? [],
    reservedIds: [...new Set(prior.flatMap((r) => r.findings.map((f) => f.id)))],
  };
  const remaining = deadline - now();
  requireThat(remaining > 0, "Review paused. Deadline reached");
  const review = run({
    packet,
    timeout: Math.min(process.env.FACTORY_REVIEW_BASE_URL ? 1800000 : 240000, remaining),
    model: state.reviewer,
    ...(state.harness === "grok" ? { harness: "grok" } : {}),
  });
  return review?.then ? review.then(complete) : complete(review);
  function complete(review) {
    requireThat(
      review.session &&
        review.session !== builder &&
        !(controller && builder.startsWith(review.session)) &&
        !(controller && rounds.some((r) => r.builder?.startsWith(review.session))) &&
        !rounds.some((r) => r.session === review.session) &&
        !(state.handoffs ?? []).some((h) => h.session === review.session) &&
        review.model === state.reviewer &&
        Number.isSafeInteger(review.tokens) &&
        review.tokens > 0,
      "Invalid reviewer identity or usage",
    );
    if (!state.attempt?.accounted) state.spent += review.tokens;
    let decision;
    let withheld = [];
    try {
      // Normalize test terminology only in blocking problem statements. Screen the
      // entire result as usual before retaining it or comparing finding identities.
      if (Array.isArray(review.report?.findings)) {
        review = structuredClone(review);
        for (const f of review.report.findings) {
          if (typeof f?.problem === "string" && blocks(f)) {
            f.problem = f.problem.replace(
              /\bsynthetic +bearer[ ]+fixture(?=[.,;:!?]?(?: |$))/gi,
              "synthetic authentication fixture",
            );
          }
        }
      }
      if (controller) review = { ...review, report: plainReport(review.report) };
      if (controller && prev) review.report = carryFindings(review.report, findings);
      // Packet history is compact. Validate identities against the complete ledger.
      decision = decide(review.report, prior);
      const assessments = review.report.assessments;
      if (controller)
        requireThat(
          Array.isArray(assessments) &&
            assessments.length === count &&
            assessments.every(
              (a, i) =>
                citedAssessment(a, controller) &&
                a.number === i + 1 &&
                assessments.findIndex(
                  (other) => distinctKey(String(other?.basis)) === distinctKey(a.basis),
                ) === i,
            ),
          "Missing criterion assessment",
        );
      else
        requireThat(
          assessments?.length === count &&
            assessments.every(
              (a, i) =>
                exactFields(a, "number verified basis") &&
                a.number === i + 1 &&
                observedResult(a.basis) &&
                a.basis.includes(evidence[i].target) &&
                (!a.verified || explains(a.basis, evidence[i], conditions[i])) &&
                a.basis.includes(measurement(evidence[i].workflow)[0]) &&
                /\b(?:matches|differs|contradicts|conflicts|confirms|supports|fails|lacks|exceeds|falls short|cannot verify)\b/i.test(
                  a.basis,
                ) &&
                comparisonText(a.basis, evidence[i]).split(/\s+/).length >= 6 &&
                a.basis.includes(measurement(evidence[i].result)[0]) &&
                (!a.verified ||
                  measurement(evidence[i].expected)[0] === measurement(evidence[i].result)[0]) &&
                assessments.findIndex(
                  (other) => distinctKey(other.basis) === distinctKey(a.basis),
                ) === i &&
                typeof a.verified === "boolean",
            ),
          "Missing criterion assessment",
        );
      if (decision === "pass" && assessments.some((a) => !a.verified)) decision = "hold";
    } catch (error) {
      // Do not accept resolutions or persist rejected assessment text.
      const open = new Map((prev?.report.findings ?? []).map((f) => [f.id, f]));
      const safe = {
        verdict: "hold",
        summary: "Incomplete or unsafe assessment or report. Recheck every outstanding finding.",
        findings: [],
        assessments: [],
        resolved: [],
      };
      const collection = review.report?.findings;
      if (!Array.isArray(collection) || !Array.isArray(review.report?.resolved))
        state.manualReconciliation = true;
      const incoming = Array.isArray(collection) ? collection : collection?.id ? [collection] : [];
      const ids = new Set();
      for (const id of [
        ...incoming.map((f) => f?.id),
        ...(Array.isArray(review.report?.resolved) ? review.report.resolved : []),
      ]) {
        if (typeof id !== "string" || !/^F[1-9]\d{0,8}$/.test(id) || ids.has(id))
          state.manualReconciliation = true;
        ids.add(id);
      }
      for (const f of incoming) {
        const original = open.get(f?.id);
        if (original && !sameFinding(original, f)) {
          state.manualReconciliation = true;
          continue;
        }
        try {
          decide({ ...safe, findings: [f] });
          if (prior.some((r) => r.resolved.includes(f.id))) {
            state.manualReconciliation = true;
            continue;
          }
          const old = open.get(f.id);
          if (!old || priority(f) < priority(old)) open.set(f.id, f);
        } catch {
          if (
            typeof f?.id !== "string" ||
            !/^F[1-9]\d{0,8}$/.test(f.id) ||
            prior.some((r) => r.resolved.includes(f.id))
          ) {
            state.manualReconciliation = true;
            continue;
          }
          const severity = severities.includes(f.severity) ? f.severity : "critical";
          const old = open.get(f.id);
          if (!old) {
            // New finding with unsafe/malformed details: do not persist a
            // placeholder that can never be resolved. Record the ID as
            // withheld; the next review re-derives it from the diff.
            withheld.push(f.id);
            continue;
          }
          if (priority({ severity }) < priority(old))
            open.set(f.id, {
              id: f.id,
              severity,
              location: old?.location ?? "Reviewer report",
              problem: old?.problem ?? "Unsafe or malformed details withheld.",
              fix: "Obtain a sanitized independent assessment of this finding.",
              verify: "Explicitly recheck this ID before any approval.",
            });
        }
      }
      if (state.manualReconciliation)
        safe.summary +=
          " Invalid collection, changed identity, untrusted or duplicate finding ID. Manual reconciliation required.";
      if (!open.size && !state.manualReconciliation && !withheld.length) throw error;
      review.report = { ...safe, findings: [...open.values()] };
      decision = decide(review.report, prior);
      if (withheld.length) decision = "hold";
    }
    const stalled = decision === "repair" && stalledRepairs(rounds, review.report);
    if (
      stalled ||
      now() >= deadline ||
      state.spent > budget ||
      (decision === "repair" && rounds.filter((r) => r.report).length + 1 >= limit)
    )
      decision = "hold";
    const round = {
      ...review,
      ...(withheld.length ? { withheld } : {}),
      base,
      head,
      builder,
      builderModel: model,
      criteriaHash: digest(criteria),
      evidence,
      ...(controller ? { controller } : {}),
      answers,
      decision,
      number: rounds.length + 1,
    };
    rounds.push(round);
    if (decision === "hold") {
      state.stopped = true;
      round.reason =
        state.spent > budget
          ? "Token budget exhausted"
          : now() >= deadline
            ? "Review deadline reached"
            : rounds.filter((r) => r.report).length >= limit
              ? "Round limit reached"
              : stalled
                ? "Three repair reviews without reduced blocker severity or count. Reassess scope and root causes before continuing"
                : "Reviewer needs further evidence";
    }
    return round;
  }
}

export function findingDetails(report) {
  return report.findings.map(
    (f) =>
      "**" +
      (blocks(f) ? "Blocking · " : f.severity === "low" ? "Suggestion · " : "Advisory · ") +
      f.severity.toUpperCase() +
      " " +
      f.id +
      (f.impact ? " (" + f.impact + ")" : "") +
      "** · " +
      f.location +
      " — " +
      f.problem +
      " " +
      f.fix +
      " Verify — " +
      f.verify,
  );
}
export function messages(r) {
  const prefix = " · Round " + r.number + " · " + r.head.slice(0, 12);

  if (r.deliveryHold) {
    const history = [];
    if (!r.postedBodies.length && r.number > 1 && r.answers && !r.interrupted)
      history.push(messages({ ...r, deliveryHold: null })[0]);
    if (r.report?.resolved.length)
      history.push(
        "Reviewer verified fixes on the prior revision — " + r.report.resolved.join(", "),
      );
    if (r.report) history.push(...findingDetails(r.report));
    return [
      ...r.postedBodies,
      "**Controller" +
        prefix +
        " · hold**\n\n" +
        r.deliveryHold +
        (r.intervention
          ? " " + r.intervention
          : " Reconcile outstanding findings — " + openIds(r)) +
        (history.length
          ? "\n\nEvidence from the prior snapshot only. No current approval.\n\n" +
            history.join("\n\n")
          : ""),
    ];
  }
  const items = [];
  if (r.number > 1 && r.answers && r.controller && r.repair)
    items.push(
      "**Builder" +
        prefix +
        "**\n\nThe repair worker changed the code after the previous review. Its unverified report — " +
        r.controller.worker.summary +
        " Tests — " +
        r.controller.worker.tests,
    );
  else if (r.number > 1 && r.answers && r.controller)
    items.push("**Builder" + prefix + "**\n\nController evidence for a fresh review.");
  else if (r.number > 1 && r.answers)
    items.push(
      "**Builder" +
        prefix +
        "**\n\n" +
        Object.entries(r.answers)
          .map(
            ([id, body]) =>
              id +
              (body.dispute ? " disputed — " : " fixed — ") +
              body.response +
              " Check — " +
              body.check +
              " — " +
              body.result,
          )
          .join("\n\n") +
        "\n\nChecks — " +
        r.evidence.map((entry, i) => i + 1 + ". " + entry.check + " — " + entry.result).join("\n"),
    );
  if (r.interrupted || r.repeated?.length)
    return [
      [
        "**Controller" + prefix + " · hold**",
        r.intervention,
        "No independent disposition. Submitted builder evidence only.",
        ...items,
      ].join("\n\n"),
    ];
  if (r.intervention) return [...items, "**Controller" + prefix + " · hold**\n\n" + r.intervention];
  const details = findingDetails(r.report);
  if (r.report.resolved.length) details.unshift("Verified fixes — " + r.report.resolved.join(", "));
  items.push(
    [
      "**Reviewer" + prefix + " · " + r.decision + "**",
      r.reviewFrom && r.reviewFrom !== r.base
        ? "Repair review since " + r.reviewFrom.slice(0, 12)
        : r.repair
          ? "Full review after the repair of " + r.repair.slice(0, 12)
          : "",
      r.report.summary,
      r.controller ? "CI — " + r.controller.ci.check + " passed on " + r.head.slice(0, 12) : "",
      ...r.report.assessments.map(
        (a) =>
          "Criterion " +
          a.number +
          (a.verified ? " verified — " : " open — ") +
          (r.controller && a.file ? a.file + " — " : "") +
          a.basis,
      ),
      ...details,
      r.decision === "hold" ? r.reason + ". Reconcile unresolved findings before a new run." : "",
    ]
      .filter(Boolean)
      .join("\n\n"),
  );
  return items;
}

export function ready(state, { issue, base, head, criteria }) {
  const r = state.rounds.at(-1);
  return (
    !state.pending &&
    !state.attempt &&
    !state.stopped &&
    !state.manualReconciliation &&
    state.issue === issue &&
    r?.decision === "pass" &&
    r.report.assessments.length === r.evidence.length &&
    r.report.assessments.every(
      (a, i) =>
        a.verified === true &&
        (r.controller
          ? validController(r.controller, head) && citedAssessment(a, r.controller)
          : explains(a.basis, r.evidence[i], [])),
    ) &&
    decide(
      r.report,
      state.rounds
        .slice(0, -1)
        .map((x) => x.report)
        .filter(Boolean),
    ) === "pass" &&
    r.base === base &&
    r.head === head &&
    r.criteriaHash === digest(criteria) &&
    r.comments.length === messages(r).length
  );
}

const read = (path) => JSON.parse(readFileSync(path, "utf8"));
export async function deliver(state, post, save, beforeWrite = () => {}, afterReceipt = () => {}) {
  const round = state.rounds.at(-1);
  for (const [i, body] of messages(round).entries()) {
    if (round.comments[i]) continue;
    const retry = !!state.pending;
    if (!retry) await beforeWrite(body);
    state.pending ??= { id: randomUUID(), body, parentId: state.thread };
    requireThat(state.pending.body === body, "Comment changed");
    save();
    const id = await post(state.pending, retry);
    requireThat(id === state.pending.id, "Unconfirmed comment");
    state.thread ??= id;
    round.comments.push(id);
    delete state.pending;
    if (retry) afterReceipt(body);
    save();
  }
}

export function requirePass(root, id, issue, base, head) {
  const state = read(join(root, "independent-review.json"));
  const input = read(join(root, "review-input.json"));
  requireThat(
    !state.attempt &&
      state.id === id &&
      input.head === head &&
      input.base === base &&
      state.rounds.at(-1)?.inputHash === digest(input) &&
      ready(state, { issue, base, head, criteria: input.criteria }),
    "Independent review required for this revision",
  );
  return input.criteria;
}

// What automatic delivery does after the latest round: "repair", "followup", or "stop".
export function nextStep(state, now = Date.now()) {
  const last = state.rounds.at(-1);
  if (!last?.controller || !last.report || last.deliveryHold || last.withheld) return "stop";
  if (state.manualReconciliation) return "stop";
  const open = last.report.findings;
  if (last.decision === "pass") return open.length ? "followup" : "stop";
  if (!open.some(blocks)) return "stop";
  const done = state.rounds.filter((r) => r.report).length;
  if (
    last.decision === "repair" &&
    !state.stopped &&
    done < REPAIR_ROUNDS &&
    now < state.deadline &&
    state.spent < state.budget
  )
    return "repair";
  return "followup";
}

function openIds(last) {
  return last?.outstanding ?? (last?.report?.findings.map((f) => f.id).join(", ") || "none");
}
const baseMismatch = "Remote main changed. Reconcile the base and repeat independent review.";
const draftMismatch = "Remote draft head changed. Reconcile the published and local revisions.";
function github(args) {
  return execFileSync("gh", args, {
    encoding: "utf8",
    timeout: 15000,
    stdio: ["ignore", "pipe", "pipe"],
    env: {
      PATH: process.env.PATH,
      HOME: process.env.HOME,
      GH_TOKEN: process.env.GH_TOKEN,
      GITHUB_TOKEN: process.env.GITHUB_TOKEN,
    },
  });
}
// Controller evidence claims green CI on an open draft. Confirm both independently.
function checkControllerCI(meta, head) {
  const rows = JSON.parse(
    github([
      "pr",
      "list",
      "--repo",
      meta.repo,
      "--state",
      "open",
      "--head",
      "factory-eval/" + meta.issue_id,
      "--json",
      "headRefOid,statusCheckRollup",
    ]),
  );
  const checks = rows[0]?.statusCheckRollup;
  requireThat(
    rows.length === 1 &&
      rows[0].headRefOid === head &&
      Array.isArray(checks) &&
      checks.some(
        (c) =>
          c.name === "Repository quality" && c.status === "COMPLETED" && c.conclusion === "SUCCESS",
      ) &&
      checks.every((c) =>
        c.status === "COMPLETED"
          ? ["SUCCESS", "NEUTRAL", "SKIPPED"].includes(c.conclusion)
          : c.state === "SUCCESS",
      ),
    controllerError,
  );
}
function checkDraft(meta, base, head) {
  const rows = JSON.parse(
    github([
      "pr",
      "list",
      "--repo",
      meta.repo,
      "--state",
      "open",
      "--head",
      "factory-eval/" + meta.issue_id,
      "--json",
      "isDraft,isCrossRepository,baseRefName,baseRefOid,headRefOid",
    ]),
  );
  requireThat(
    Array.isArray(rows) &&
      rows.length <= 1 &&
      rows.every(
        (p) => p.isDraft === true && p.isCrossRepository === false && p.baseRefName === meta.base,
      ),
    "Reconcile PR",
  );
  const currentBase = rows.length
    ? rows[0].baseRefOid
    : github([
        "api",
        "repos/" + meta.repo + "/git/ref/heads/" + meta.base,
        "--jq",
        ".object.sha",
      ]).trim();
  requireThat(currentBase === base, baseMismatch);
  requireThat(!rows.length || rows[0].headRefOid === head, draftMismatch);
}

// Why the controller chose a local reviewer (ADR 0008). Kept private in the ledger.
function fallbackRecord(value) {
  const { from, reason, until } = JSON.parse(value);
  requireThat(
    typeof from === "string" &&
      /^[a-z]+$/.test(from) &&
      typeof reason === "string" &&
      reason.length <= 500 &&
      (until == null || Number.isSafeInteger(until)),
    "Invalid review fallback",
  );
  return { from, reason, until: until ?? null };
}
// Which harness reviews (ADR 0009). Older ledgers have none and used Codex.
function reviewHarness(env = process.env) {
  const asked = env.FACTORY_REVIEW_HARNESS;
  if (asked === "grok") {
    requireThat(
      /^grok-[a-z0-9][a-z0-9.-]{0,40}$/.test(env.FACTORY_REVIEWER_MODEL ?? "") &&
        !env.FACTORY_REVIEW_BASE_URL,
      "A Grok review needs a Grok model",
    );
    return "grok";
  }
  requireThat(!asked, "Unknown review harness");
  return env.FACTORY_REVIEW_BASE_URL ? "ollama" : "codex";
}
const sessionFailure = "Review failed or timed out. Reconcile before retry.";
const holdRound = (state, attempt, head, base, last, reason) => ({
  head,
  base,
  decision: "hold",
  ...attempt,
  builder: attempt.builder,
  builderModel: attempt.builderModel,
  answers: attempt.answers,
  evidence: attempt.evidence,
  outstanding: openIds(last),
  repeated: [],
  intervention: reason + " Open findings — " + openIds(last),
  number: state.rounds.length + 1,
  comments: [],
  attempt: attempt.id,
});

export async function main([mode, root, approval], post, reviewer = reviewSession) {
  const meta = read(join(root, "run.json"));
  const file = join(root, "independent-review.json");
  const lock = file + ".lock";
  const raw = (...args) =>
    new TextDecoder("utf-8", { fatal: true }).decode(
      execFileSync(
        "git",
        [
          "-c",
          "core.fsmonitor=false",
          "-c",
          "core.hooksPath=/dev/null",
          "-C",
          meta.workspace,
          ...args,
        ],
        {
          stdio: ["ignore", "pipe", "pipe"],
          env: {
            PATH: process.env.PATH,
            GIT_CONFIG_NOSYSTEM: "1",
            GIT_CONFIG_GLOBAL: "/dev/null",
            GIT_OPTIONAL_LOCKS: "0",
            GIT_ALLOW_PROTOCOL: "",
            GIT_NO_REPLACE_OBJECTS: "1",
          },
        },
      ),
    );
  const git = (...args) => raw(...args).trim();
  requireThat(
    meta.repo === "sondy91/software-factory" &&
      (meta.base === "main" || /^factory-eval\/[0-9a-f-]{36}$/.test(meta.base)),
    "Wrong factory workspace",
  );
  mkdirSync(lock, { mode: 0o700 });
  try {
    const state = existsSync(file)
      ? read(file)
      : {
          issue: meta.issue_key,
          id: meta.issue_id,
          run: randomUUID(),
          rounds: [],
          limit: 8,
          deadline: Date.now() + 86400000,
          budget: 400000,
          spent: 0,
          reviewer: process.env.FACTORY_REVIEWER_MODEL || "gpt-6.3-astra",
          harness: reviewHarness(),
          ...(process.env.FACTORY_REVIEW_FALLBACK
            ? { fallback: fallbackRecord(process.env.FACTORY_REVIEW_FALLBACK) }
            : {}),
        };
    requireThat(state.issue === meta.issue_key && state.id === meta.issue_id, "Wrong review run");
    const save = () => {
      const tmp = file + "." + randomUUID();
      writeFileSync(tmp, JSON.stringify(state), { mode: 0o600, flag: "wx", flush: true });
      renameSync(tmp, file);
    };
    let head = "unavailable";
    const base = meta.base_sha;
    const last = state.rounds.at(-1);
    const approvalFor = (r) =>
      digest([state.run, state.id, state.thread ?? null, r.inputHash, messages(r)]);
    const renewal = () =>
      state.stopped &&
      last &&
      last === state.rounds.at(-1) &&
      !state.pending &&
      !state.attempt &&
      state.thread &&
      last.comments.length === messages(last).length
        ? digest(["continue", state])
        : null;
    if (mode === "continue") {
      requireThat(
        approval && approval === renewal(),
        "Reconcile the stopped ledger and approve its continuation",
      );
      (state.continuations ??= []).push({
        approval,
        after: last.number,
        thread: state.thread,
        adjudicated: last.repeated ?? [],
        outstanding: openIds(last),
        deadline: state.deadline,
        budget: state.budget,
        limit: state.limit,
        spent: state.spent,
        unknownUsage: state.rounds.filter((r) => r.usageUnknown).map((r) => r.attempt),
      });
      state.stopped = false;
      // Operator approval of the continuation is the reconciliation for a
      // changed finding identity; the loop keeps the original finding set.
      state.manualReconciliation = false;
      state.deadline = Date.now() + 86400000;
      save();
      return {
        run: state.run,
        thread: state.thread,
        after: last.number,
        outstanding: openIds(last),
      };
    } else if (mode === "interrupt") {
      requireThat(
        state.attempt && approval === state.attempt.id && !state.pending,
        "Confirm the interrupted attempt ID after process reconciliation",
      );
      state.stopped = true;
      state.rounds.push({
        ...state.attempt,
        attempt: state.attempt.id,
        interrupted: true,
        number: state.rounds.length + 1,
        decision: "hold",
        comments: [],
        outstanding: openIds(last),
        intervention:
          "Reviewer interrupted. Reconcile the recorded session before starting a new run. Open findings — " +
          openIds(last),
      });
      delete state.attempt;
      save();
    } else if (mode === "handoff" || mode === "abandon") {
      const held = state.interrupted;
      requireThat(
        held && approval === held.id && !state.attempt && !state.rounds.length,
        "No interrupted review attempt matches",
      );
      delete state.interrupted;
      if (mode === "abandon") {
        state.stopped = true;
        state.rounds.push(holdRound(state, held, held.head, base, last, sessionFailure));
        save();
      } else {
        // The controller confirmed a usage limit. Switch reviewers once.
        const next = process.env.FACTORY_REVIEWER_MODEL;
        requireThat(
          next && next !== state.reviewer && process.env.FACTORY_REVIEW_BASE_URL,
          "A review handoff needs a local reviewer",
        );
        state.fallback = fallbackRecord(process.env.FACTORY_REVIEW_FALLBACK ?? "{}");
        state.handoffs = [{ ...held, attempt: held.id, to: next }];
        state.reviewer = next;
        state.harness = "ollama";
        state.deadline = Date.now() + 86400000;
        save();
        return { decision: "handoff", reviewer: next };
      }
    } else if (mode === "move") {
      // The cloud reviewer ran out of usage between automatic rounds. Switch once.
      const next = process.env.FACTORY_REVIEWER_MODEL;
      requireThat(
        last?.controller &&
          last.decision === "repair" &&
          !state.stopped &&
          !state.pending &&
          !state.attempt &&
          !state.interrupted &&
          !state.handoffs &&
          !state.fallback &&
          ["codex", "grok"].includes(state.harness) &&
          last.comments.length === messages(last).length,
        "This review cannot move to another reviewer",
      );
      requireThat(
        next && next !== state.reviewer && process.env.FACTORY_REVIEW_BASE_URL,
        "A review handoff needs a local reviewer",
      );
      state.fallback = fallbackRecord(process.env.FACTORY_REVIEW_FALLBACK ?? "{}");
      state.handoffs = [
        { after: last.number, model: state.reviewer, harness: state.harness, to: next },
      ];
      state.reviewer = next;
      state.harness = "ollama";
      state.deadline = Math.max(state.deadline, Date.now() + 86400000);
      save();
      return { decision: "handoff", reviewer: next };
    } else if (mode === "run") {
      requireThat(!state.interrupted, "Reconcile interrupted reviewer attempt");
      requireThat(
        !state.handoffs || state.reviewer === process.env.FACTORY_REVIEWER_MODEL,
        "This review moved to another reviewer",
      );
      requireThat(
        (state.harness === "grok") === (process.env.FACTORY_REVIEW_HARNESS === "grok"),
        "This review belongs to another harness",
      );
      // A local model name must never reach the cloud, nor the reverse.
      if (process.env.FACTORY_REVIEW_LOOP === "1" && last)
        requireThat(
          (state.harness === "ollama") === Boolean(process.env.FACTORY_REVIEW_BASE_URL) &&
            state.reviewer === (process.env.FACTORY_REVIEWER_MODEL || "gpt-6.3-astra"),
          "This review belongs to another reviewer",
        );
      requireThat(
        !state.stopped &&
          !state.pending &&
          !state.attempt &&
          (!last || last.comments.length === messages(last).length),
        "Reconcile previous round first",
      );
      // Waiting for usage between automatic rounds must not expire the ledger.
      if (process.env.FACTORY_REVIEW_LOOP === "1" && last?.controller && last.decision === "repair")
        state.deadline = Math.max(state.deadline, Date.now() + 86400000);
      state.attempt = {
        head,
        base,
        id: randomUUID(),
        session: null,
        tokens: null,
        model: state.reviewer,
        ...(state.harness ? { harness: state.harness } : {}),
      };
      save();
      let round;
      let reason = "Refresh the clean workspace and exact base and head.";
      try {
        head = git("rev-parse", "HEAD");
        state.attempt.head = head;
        requireThat(
          git("branch", "--show-current") === "factory-eval/" + meta.issue_id,
          "Wrong branch",
        );
        const keys = git("config", "--local", "--no-includes", "--name-only", "--list").split("\n");
        requireThat(
          keys.every((k) =>
            /^(?:core\.(?:repositoryformatversion|bare|filemode|logallrefupdates|ignorecase|precomposeunicode)|branch\..+|remote\..+|user\.(?:name|email)|factory\..+)$/i.test(
              k,
            ),
          ),
          "Unsafe Git configuration",
        );
        requireThat(
          sha.test(base) && git("status", "--porcelain", "--ignore-submodules=all") === "",
          "Dirty workspace",
        );
        git("merge-base", "--is-ancestor", base, head);
        reason = "Provide review-input.json with current base and candidate head.";
        const input = read(join(root, "review-input.json"));
        requireThat(input.head === head && input.base === base, "Stale evidence");
        reason = "Inspect omitted, binary or submodule changes and the dedicated reviewer home.";
        function snapshot(from) {
          const inventory = git(
            "diff-tree",
            "--no-commit-id",
            "-r",
            "--raw",
            "--no-renames",
            "--ignore-submodules=none",
            from,
            head,
            "--",
          );
          const diff = raw(
            "diff",
            "--no-color",
            "--no-ext-diff",
            "--no-textconv",
            "--no-renames",
            "--ignore-submodules=none",
            "--full-index",
            "--src-prefix=a/",
            "--dst-prefix=b/",
            from,
            head,
            "--",
          );
          requireThat(
            (state.harness === "grok" || process.env.CODEX_HOME) &&
              inventory &&
              !/^:(?:160000|\d+ 160000)/m.test(inventory) &&
              !/^Binary files .* differ$/m.test(diff) &&
              inventory.split("\n").every((line, i) => {
                const name = line.split("\t")[1];
                return (
                  name &&
                  /^[a-zA-Z0-9_.\/ -]+$/.test(name) &&
                  Array.from(diff.matchAll(/^diff --git (.*)$/gm))[i]?.[1] ===
                    "a/" + name + " b/" + name
                );
              }) &&
              inventory.split("\n").length === diff.match(/^diff --git /gm)?.length,
            "Unsupported snapshot",
          );
          return diff;
        }
        const diff = snapshot(base);
        // Only a completed review establishes a baseline. The previous head
        // comes from the ledger (recorded by the controller), never from a
        // builder-supplied range, so any reported round can anchor a delta.
        const previous = state.rounds.at(-1);
        let delta;
        if (
          previous?.report &&
          previous.base === base &&
          previous.criteriaHash === digest(input.criteria) &&
          previous.head !== head &&
          sha.test(previous.head)
        ) {
          git("merge-base", "--is-ancestor", previous.head, head);
          delta = snapshot(previous.head);
          requireThat(!sensitiveDiff(delta), "Inspect sensitive candidate diff before review");
        }
        reason = "Restore draft status or reconcile the GitHub branch before review.";
        checkDraft(meta, base, head);
        if (input.controller !== undefined) checkControllerCI(meta, head);
        reason = "Check each criterion, evidence, builder identity, limits and replies.";
        // Later controller rounds judge every criterion again, so they need the full diff.
        const repaired = input.controller !== undefined && previous?.report ? previous.head : null;
        round = await reviewRound(state, { ...input, diff }, async (options) => {
          if (delta && repaired) {
            options.packet.from = previous.head;
            options.packet.repair = delta;
          } else if (delta) {
            options.packet.scope = "repair";
            options.packet.from = previous.head;
            options.packet.diff = delta;
          }
          state.attempt.usageUnknown = true;
          state.attempt.builder = input.builder;
          state.attempt.builderModel = input.model;
          state.attempt.answers = input.answers;
          state.attempt.evidence = input.evidence;
          if (input.controller) state.attempt.controller = input.controller;
          save();
          reason = "Inspect malformed or incomplete reviewer output before retry.";
          const record = (info) => {
            if (info.tokens !== undefined) {
              requireThat(
                Number.isSafeInteger(info.tokens) &&
                  info.tokens > 0 &&
                  (!state.attempt.accounted || state.attempt.tokens === info.tokens),
                "Malformed reviewer event",
              );
              if (!state.attempt.accounted) state.spent += info.tokens;
              state.attempt.accounted = true;
              state.attempt.usageUnknown = false;
            }
            Object.assign(state.attempt, info);
            save();
          };
          const response = await reviewer({ ...options, record });
          record({ session: response.session, tokens: response.tokens });
          return response;
        });
        round.reviewFrom = delta && !repaired ? previous.head : base;
        if (repaired) round.repair = repaired;
        if (state.harness) round.harness = state.harness;
        round.inputHash = digest(input);
      } catch (error) {
        if (
          process.env.FACTORY_REVIEW_HANDOFF === "1" &&
          error.exited === true &&
          state.attempt.controller &&
          !state.rounds.length &&
          !state.handoffs &&
          !state.fallback
        ) {
          state.interrupted = state.attempt;
          delete state.attempt;
          save();
          return { decision: "interrupted", attempt: state.interrupted.id };
        }
        state.stopped = true;
        if (
          [
            "Include a criterion-specific action, expected behavior and observed result",
            "Identify the affected location and record verification for each reply",
            "Specify distinct reproduction steps for each criterion",
            baseMismatch,
            draftMismatch,
            "Malformed reviewer event",
            "Repeated disagreement. Operator decision required",
            "Provide distinct observed results for each criterion",
            "Provide one result per acceptance criterion",
            "Unsafe Git configuration",
            "Review paused. Round limit reached",
            "Stalled. Commit a repair before re-review.",
            "Review paused. Deadline reached",
            "Review paused. Token budget exhausted",
            "Missing criterion assessment",
            "Provide a finding response, check and observed result",
            "Reply to each blocking finding",
            "Inspect sensitive candidate diff before review",
            "Use a single acceptance list with indented continuation lines",
            "Verify every acceptance condition in the observation and assessment",
            "Unsafe criterion text",
            "Unknown reply",
            "Unsafe or missing reviewer text",
            "Unsafe or missing builder identity",
            "Unsafe or missing builder model",
            "Unsafe or missing criterion check",
            "Unsafe or missing reply check",
            "Invalid reviewer identity or usage",
            "Already reviewed. Supply new evidence for disputes",
            "Review failed or timed out. Reconcile before retry.",
            controllerError,
          ].includes(error.message)
        )
          reason = error.message;
        round = {
          head,
          base,
          decision: "hold",
          ...state.attempt,
          builder: state.attempt.builder,
          builderModel: state.attempt.builderModel,
          answers: state.attempt.answers,
          evidence: state.attempt.evidence,
          outstanding: openIds(last),
          repeated: error.repeated ?? [],
          intervention:
            reason +
            (error.repeated ? " Adjudicate — " + error.repeated.join(", ") + "." : "") +
            " Open findings — " +
            openIds(last),
          number: state.rounds.length + 1,
        };
        state.rounds.push(round);
      }
      round.comments = [];
      round.attempt = state.attempt.id;
      delete state.attempt;
      save();
    } else if (mode === "post") {
      requireThat(
        !state.attempt && last && approval === approvalFor(last),
        "Review exact comment text first",
      );
      let send;
      let currentCriteria;
      async function prepare() {
        if (post) return (item, retry) => post(state, item, retry);
        const transport = await (await import("./review-comments.mjs")).prepareComment(state);
        currentCriteria = transport.description;
        return transport;
      }
      function verifySnapshot(body) {
        if (body.startsWith("**Controller")) return;
        let message =
          "Checkout changed or unavailable. Restore the reviewed revision and reconcile the receipt.";
        try {
          requireThat(
            last.head === git("rev-parse", "HEAD") &&
              last.base === base &&
              git("branch", "--show-current") === "factory-eval/" + meta.issue_id,
            "Snapshot changed",
          );
          message =
            "Linear acceptance criteria changed. Reconcile the issue description and repeat review.";
          if (!post)
            requireThat(
              typeof currentCriteria === "string" && last.criteriaHash === digest(currentCriteria),
              message,
            );
          message = "Restore the PR to draft.";
          checkDraft(meta, base, last.head);
        } catch (error) {
          if ([baseMismatch, draftMismatch].includes(error.message)) message = error.message;
          last.postedBodies = messages(last).slice(0, last.comments.length);
          last.deliveryHold = message;
          last.decision = "hold";
          state.stopped = true;
          save();
          throw Error(message + " Preview the hold before posting");
        }
      }
      const beforeWrite = async (body) => {
        send = await prepare();
        verifySnapshot(body);
      };
      await deliver(
        state,
        async (item, retry) => (retry ? (await prepare())(item, true) : send(item, false)),
        save,
        beforeWrite,
        verifySnapshot,
      );
    } else requireThat(mode === "show", "Use run, show, post, interrupt or continue");
    const result = state.rounds.at(-1);
    if (state.attempt || state.interrupted)
      throw Error(state.intervention ?? "Reconcile interrupted reviewer attempt");
    if (result)
      return {
        decision: result.decision,
        comments: messages(result),
        ...(process.env.FACTORY_REVIEW_LOOP === "1" ? { next: nextStep(state) } : {}),
        approval: approvalFor(result),
        continuation: renewal(),
      };
  } finally {
    rmdirSync(lock);
  }
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href)
  main(process.argv.slice(2))
    .then((result) => console.log(JSON.stringify(result, null, 2)))
    .catch((e) => {
      console.error(e.message);
      process.exitCode = 1;
    });
