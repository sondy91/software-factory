// Screen a worker diff before unattended publication and build review input.
import { execFileSync, spawnSync } from "node:child_process";
import {
  mkdtempSync,
  readFileSync,
  realpathSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { grokSecrets, leaks } from "./grok-session.mjs";
import { controllerInput, sensitiveDiff } from "./review-loop.mjs";

export const LIMITS = { bytes: 262_144, files: 20, lines: 2000 };
const config = fileURLToPath(new URL("../eval/delivery-gitleaks.toml", import.meta.url));

const protectedPaths = [
  [
    "CI configuration",
    /(^|\/)(\.github|\.circleci|\.buildkite)\/|(^|\/)(\.gitlab-ci\.yml|jenkinsfile|\.travis\.yml)$/,
  ],
  [
    "Git hooks",
    /(^|\/)(\.husky|\.githooks|hooks)\/|(^|\/)(\.?pre-commit-config\.ya?ml|\.?lefthook.*\.ya?ml|\.envrc|\.gitattributes|\.gitignore|\.gitmodules)$/,
  ],
  [
    "dependencies",
    /(^|\/)(vendor|node_modules|deps)\/|(^|\/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-.*|bun\.lockb?|\.npmrc|\.yarnrc.*|mix\.(exs|lock)|rebar\.(config|lock)|go\.(mod|sum|work)|cargo\.(toml|lock)|gemfile(\.lock)?|requirements.*\.txt|pyproject\.toml|uv\.lock|poetry\.lock|pipfile(\.lock)?|dockerfile.*|.*compose\.ya?ml|\.?mise\.toml|\.tool-versions|\.nvmrc|\.node-version|makefile)$/,
  ],
  [
    "agent instructions",
    /(^|\/)(agents|agent|claude|gemini|soul|grok)(\.(local|override))?\.md$|(^|\/)\.(codex|claude|claude-plugin|cursor|cursor-plugin|agents|grok|grok-plugin)\/|(^|\/)(\.cursor(rules|ignore|indexingignore)|\.grokignore|\.mcp\.json|\.lsp\.json)$/,
  ],
  ["evaluation setup", /^eval\//],
  // Only the scripts that decide what lands unattended stay protected.
  // Feature scripts (factory_cli, factory_queue, factory_run, new modules
  // and their tests) are guarded by independent review, CI and the repair
  // loop instead; banning all of scripts/ parked nearly every run, since
  // the factory itself lives there.
  [
    "factory gate scripts",
    /^scripts\/(delivery-screen|review-loop|factory-preflight|factory_claim|factory_deliver|factory_repair|publish_factory_result|commit_factory_result|check_factory_scripts|factory_service|factory_ops)\.(?:mjs|exs|sh)$/,
  ],
  [
    "quality gate configuration",
    /(^|\/)(\.formatter\.exs|\.prettier.*|prettier\.config\..*|\.markdownlint.*|\.?gitleaks.*|\.editorconfig|\.credo\.exs)$/,
  ],
];

export function protectedReason(path) {
  const name = path.toLowerCase();
  return protectedPaths.find(([, pattern]) => pattern.test(name))?.[0] ?? null;
}

export function scanSecrets(content) {
  // Run from an empty directory so no candidate ignore file applies.
  const empty = mkdtempSync(join(tmpdir(), "factory-scan-"));
  try {
    const result = spawnSync(
      "gitleaks",
      [
        "stdin",
        "--config",
        config,
        "--gitleaks-ignore-path",
        empty,
        "--ignore-gitleaks-allow",
        "--redact",
        "--no-banner",
        "--exit-code",
        "7",
        "--timeout",
        "60",
      ],
      {
        cwd: empty,
        input: content,
        env: { PATH: process.env.PATH, HOME: empty },
        stdio: ["pipe", "ignore", "ignore"],
        timeout: 90_000,
      },
    );
    if (result.status === 0) return null;
    return result.status === 7 ? "gitleaks found a possible secret" : "gitleaks could not run";
  } finally {
    rmSync(empty, { recursive: true, force: true });
  }
}

const grokLogin = (env = process.env) =>
  env.HOME ? grokSecrets(join(env.HOME, ".software-factory/grok")) : [];

export function knownSecrets(env = process.env) {
  const values = [env.LINEAR_API_KEY];
  try {
    const auth = JSON.parse(readFileSync(join(env.CODEX_HOME, "auth.json"), "utf8"));
    values.push(auth.OPENAI_API_KEY, auth.tokens?.access_token, auth.tokens?.refresh_token);
    values.push(auth.tokens?.id_token);
  } catch {
    // No hosted login to compare against.
  }
  // A distinctive slice also catches a partially copied credential.
  return values
    .filter((v) => typeof v === "string" && v.length >= 20)
    .flatMap((v) => [v, v.slice(-20)])
    .concat(grokLogin(env));
}

// Returns null when the diff may be published unattended, or the reason to park.
export function screen(raw, { scan = scanSecrets, secrets = knownSecrets() } = {}) {
  if (raw.length === 0) return "The worker made no changes";
  if (raw.length > LIMITS.bytes) return `The diff is larger than ${LIMITS.bytes / 1000} KB`;
  let diff;
  try {
    diff = new TextDecoder("utf-8", { fatal: true }).decode(raw);
  } catch {
    return "The diff is not valid UTF-8 text";
  }
  if (/^GIT binary patch$|^Binary files .* differ$/m.test(diff) || diff.includes("\0"))
    return "The diff contains binary files";
  if (
    /^(?:new file mode|deleted file mode|new mode|old mode|index \S+) (?:120000|160000)$/m.test(
      diff,
    )
  )
    return "The diff changes a symlink or submodule";
  if (/^(?:new|old) mode /m.test(diff)) return "The diff changes file permissions";

  const headers = diff.match(/^diff --git .*$/gm) ?? [];
  const files = headers.map((h) => /^diff --git a\/([a-zA-Z0-9_.\/-]+) b\/\1$/.exec(h)?.[1]);
  if (!files.length || files.some((f) => !f)) return "The diff has unsupported file names";
  if (files.length > LIMITS.files) return `The diff changes more than ${LIMITS.files} files`;
  const lines = diff.match(/^[+-]/gm)?.length ?? 0;
  if (lines > LIMITS.lines) return `The diff changes more than ${LIMITS.lines} lines`;

  for (const file of files) {
    const reason = protectedReason(file);
    if (reason) return `${file} touches ${reason}`;
  }
  if (secrets.some((secret) => diff.includes(secret)))
    return "The diff contains a factory credential";
  if (sensitiveDiff(diff)) return "The diff contains sensitive-looking text";
  const added = diff
    .split("\n")
    .filter((line) => line.startsWith("+") && !line.startsWith("+++ "))
    .map((line) => line.slice(1))
    .join("\n");
  return scan(added + "\n");
}

// `repair` names a later commit and its worker's report. It replaces the input
// of the previous round and keeps that round's criteria.
export function prepareInput(root, { criteria, builder, model, repair }, secrets = grokLogin()) {
  const meta = JSON.parse(readFileSync(join(root, "run.json"), "utf8"));
  const target = join(root, "review-input.json");
  const { commit } = repair ?? JSON.parse(readFileSync(join(root, "commit.json"), "utf8"));
  const report = repair
    ? repair.report
    : JSON.parse(readFileSync(join(root, "report.json"), "utf8"));
  if (repair) {
    if (!/^[a-f0-9]{40}$/.test(commit ?? "")) throw Error("Invalid repair commit");
    criteria = JSON.parse(readFileSync(target, "utf8")).criteria;
  }
  if (leaks(JSON.stringify(report), secrets))
    throw Error("The worker report contains a factory credential");
  const files = execFileSync(
    "git",
    [
      "-C",
      meta.workspace,
      "diff",
      "--name-only",
      "--no-renames",
      "-z",
      meta.base_sha,
      commit,
      "--",
    ],
    {
      encoding: "utf8",
      env: {
        PATH: process.env.PATH,
        GIT_CONFIG_NOSYSTEM: "1",
        GIT_CONFIG_GLOBAL: "/dev/null",
        GIT_NO_REPLACE_OBJECTS: "1",
      },
    },
  )
    .split("\0")
    .filter(Boolean);
  const input = controllerInput({
    base: meta.base_sha,
    head: commit,
    criteria,
    builder,
    model,
    files,
    report,
  });
  const path = repair ? target + ".next" : target;
  writeFileSync(path, JSON.stringify(input), { mode: 0o600, flag: "wx" });
  if (repair) renameSync(path, target);
  return input;
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const [mode, target, extra] = process.argv.slice(2);
  try {
    if (mode === "screen") {
      const reason = screen(readFileSync(target));
      console.log(JSON.stringify({ ok: !reason, reason }));
    } else if (mode === "prepare") {
      prepareInput(target, JSON.parse(readFileSync(extra, "utf8")));
      console.log(JSON.stringify({ ok: true }));
    } else throw Error("Use screen <diff> or prepare <run> <facts>");
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
