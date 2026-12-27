// Runs only inside the networkless candidate-verification container.
import { execFileSync, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { chmodSync, lstatSync, mkdtempSync, readFileSync, readdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const [
  project,
  repository,
  issue,
  base,
  candidate,
  bundleHash,
  verificationId,
  verifierHash,
  imageId,
  testMode,
] = process.argv.slice(2);
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const sha = /^[0-9a-f]{40}$/;
if (
  !uuid.test(project) ||
  !uuid.test(issue) ||
  !/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repository) ||
  !sha.test(base) ||
  !sha.test(candidate) ||
  base === candidate ||
  !/^[0-9a-f]{64}$/.test(bundleHash) ||
  !/^[0-9a-f]{32}$/.test(verificationId) ||
  !/^[0-9a-f]{64}$/.test(verifierHash) ||
  !/^sha256:[0-9a-f]{64}$/.test(imageId) ||
  !["verify-only", "npm-test"].includes(testMode)
) {
  throw new Error("Invalid candidate binding");
}
const workspace = mkdtempSync(join(tmpdir(), "candidate-verify-"));
const env = {
  PATH: "/usr/local/bin:/usr/bin:/bin",
  HOME: mkdtempSync(join(tmpdir(), "candidate-home-")),
  LC_ALL: "C",
  GIT_CONFIG_NOSYSTEM: "1",
  GIT_CONFIG_GLOBAL: "/dev/null",
  GIT_ALLOW_PROTOCOL: "file",
  GIT_NO_REPLACE_OBJECTS: "1",
  GIT_TERMINAL_PROMPT: "0",
};
const git = (...args) =>
  execFileSync("git", ["-C", workspace, "-c", "core.hooksPath=/dev/null", ...args], {
    env,
    maxBuffer: 8 * 1024 * 1024,
    stdio: ["ignore", "pipe", "pipe"],
  });
const text = (...args) =>
  git(...args)
    .toString("utf8")
    .trim();
function makeReadOnly(directory) {
  for (const entry of readdirSync(directory)) {
    const path = join(directory, entry);
    const info = lstatSync(path);
    if (info.isDirectory()) makeReadOnly(path);
    else if (info.isFile()) chmodSync(path, info.mode & 0o111 ? 0o555 : 0o444);
    else throw new Error("Unsafe checkout entry");
  }
  chmodSync(directory, 0o555);
}

function workspaceFingerprint() {
  const hash = createHash("sha256");
  let entries = 0;
  let bytes = 0;
  const decoder = new TextDecoder("utf-8", { fatal: true });
  function walk(directory, prefix) {
    const names = readdirSync(directory, { encoding: "buffer" })
      .map((name) => decoder.decode(name))
      .sort();
    for (const name of names) {
      if (!prefix && name === ".git") continue;
      const relative = prefix ? `${prefix}/${name}` : name;
      if (
        ++entries > 10000 ||
        relative.length > 1024 ||
        /[\x00-\x1f\x7f\\]/.test(relative) ||
        name.toLowerCase() === ".git"
      )
        throw new Error("Unsafe workspace path");
      const path = join(directory, name);
      const info = lstatSync(path);
      if (info.isDirectory()) {
        hash.update(JSON.stringify([relative, "directory"]));
        walk(path, relative);
      } else if (info.isFile()) {
        bytes += info.size;
        if (bytes > 64 * 1024 * 1024) throw new Error("Workspace exceeds limit");
        const content = readFileSync(path);
        hash.update(
          JSON.stringify([
            relative,
            "file",
            info.mode & 0o111,
            content.length,
            createHash("sha256").update(content).digest("hex"),
          ]),
        );
      } else {
        throw new Error("Unsafe workspace entry");
      }
    }
  }
  walk(workspace, "");
  return hash.digest("hex");
}

try {
  const actualBundleHash = () =>
    createHash("sha256").update(readFileSync("/in/candidate.bundle")).digest("hex");
  if (actualBundleHash() !== bundleHash) throw new Error("Bundle digest mismatch");
  const actualVerifierHash = () =>
    createHash("sha256").update(readFileSync("/opt/factory/verify.mjs")).digest("hex");
  if (actualVerifierHash() !== verifierHash) throw new Error("Verifier digest mismatch");
  git("init", "-q");
  git("fetch", "-q", "--no-tags", "/in/candidate.bundle", "HEAD");
  if (text("rev-parse", "FETCH_HEAD^{commit}") !== candidate) throw new Error("Candidate mismatch");
  git("cat-file", "-e", `${base}^{commit}`);
  git("merge-base", "--is-ancestor", base, candidate);
  git("fsck", "--strict", "--full", "--no-reflogs");
  const commits = text("rev-list", "--parents", `${base}..${candidate}`).split("\n");
  if (
    !commits.length ||
    commits.length > 100 ||
    commits.some((line) => !/^[0-9a-f]{40} [0-9a-f]{40}$/.test(line))
  )
    throw new Error("Merge or invalid commit chain");
  const tree = git("ls-tree", "-r", "-z", candidate);
  for (const entry of tree.toString("utf8").split("\0")) {
    if (/^(120000|160000) /.test(entry))
      throw new Error("Symlinks and submodules require separate review");
  }
  const names = git("diff", "--name-only", "--no-renames", "-z", base, candidate, "--");
  const decoded = new TextDecoder("utf-8", { fatal: true }).decode(names);
  const files = decoded.split("\0").filter(Boolean).sort();
  if (
    files.length === 0 ||
    files.length > 500 ||
    new Set(files).size !== files.length ||
    files.some(
      (file) =>
        file.length > 1024 ||
        /[\x00-\x1f\x7f\\]/.test(file) ||
        file.startsWith("/") ||
        file.split("/").some((part) => part === ".." || part.toLowerCase() === ".git"),
    )
  )
    throw new Error("Invalid changed file list");
  const diff = git(
    "diff",
    "--binary",
    "--no-ext-diff",
    "--no-textconv",
    "--no-renames",
    base,
    candidate,
    "--",
  );
  if (!diff.length || diff.length > 1024 * 1024) throw new Error("Invalid candidate diff size");
  const diffSha256 = createHash("sha256").update(diff).digest("hex");
  let test = null;
  let testOutputBase64 = null;
  if (testMode === "npm-test") {
    git("checkout", "-q", "--detach", candidate);
    const workspaceSha256 = workspaceFingerprint();
    makeReadOnly(workspace);
    chmodSync(env.HOME, 0o777);
    const testCommand = `test "$(id -u)" = 10001 && test "$(id -g)" = 10001 && test "$(awk '/CapEff/ { print $2 }' /proc/self/status)" = 0000000000000000 && exec npm test`;
    const result = spawnSync(
      "setpriv",
      [
        "--reuid=10001",
        "--regid=10001",
        "--clear-groups",
        "--no-new-privs",
        "--inh-caps=-all",
        "--ambient-caps=-all",
        "sh",
        "-c",
        testCommand,
      ],
      {
        cwd: workspace,
        env: {
          ...env,
          npm_config_offline: "true",
          npm_config_audit: "false",
          npm_config_fund: "false",
        },
        timeout: 90000,
        maxBuffer: 1024 * 1024,
        stdio: ["ignore", "pipe", "pipe"],
      },
    );
    if (result.error || result.signal || result.status !== 0) {
      process.stderr.write(
        Buffer.concat([
          result.stdout || Buffer.alloc(0),
          result.stderr || Buffer.alloc(0),
        ]).subarray(0, 32768),
      );
      throw new Error("Isolated test failed");
    }
    if (workspaceFingerprint() !== workspaceSha256)
      throw new Error("Tests changed the candidate workspace");
    const output = Buffer.concat([result.stdout, result.stderr]);
    if (output.length > 1024 * 1024) throw new Error("Isolated test output too large");
    test = {
      command: "npm-test",
      exitCode: 0,
      outputSha256: createHash("sha256").update(output).digest("hex"),
      outputBytes: output.length,
      workspaceSha256,
    };
    testOutputBase64 = output.toString("base64");
  }
  if (actualBundleHash() !== bundleHash || actualVerifierHash() !== verifierHash)
    throw new Error("Verifier input changed");
  const binding = {
    version: 1,
    project,
    repository,
    issue,
    base,
    candidate,
    bundleSha256: bundleHash,
    verificationId,
    verifierSha256: verifierHash,
    image: imageId,
    diffSha256,
    files,
    test,
  };
  const bindingSha256 = createHash("sha256").update(JSON.stringify(binding)).digest("hex");
  process.stdout.write(
    JSON.stringify({
      ...binding,
      bindingSha256,
      diffBase64: diff.toString("base64"),
      testOutputBase64,
    }) + "\n",
  );
} catch {
  process.stderr.write("Candidate verification failed; preserve the bundle for reconciliation\n");
  process.exitCode = 1;
}
