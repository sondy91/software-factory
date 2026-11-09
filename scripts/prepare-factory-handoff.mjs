import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { parseArgs } from "node:util";

const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const SHA = /^[0-9a-f]{40}$/;
const LINEAR_ISSUE =
  /^https:\/\/linear\.app\/austins-personal-workspace\/issue\/(AS-[0-9]+)(?:\/[a-z0-9-]+)?$/;

export function prepareHandoff({
  workspace,
  issueId,
  issueUrl,
  base,
  baseCommit,
  commit,
  evidence,
}) {
  const issue = LINEAR_ISSUE.exec(issueUrl ?? "")?.[1];
  if (
    !UUID.test(issueId ?? "") ||
    !issue ||
    !SHA.test(baseCommit ?? "") ||
    !SHA.test(commit ?? "")
  ) {
    throw new Error(
      "Provide the selected Linear issue UUID and URL, plus full base and worker SHAs.",
    );
  }
  if (!workspace || !base || !evidence?.trim()) {
    throw new Error("Provide the workspace path, target branch, and reviewed test evidence.");
  }

  const git = (...args) =>
    execFileSync(
      "git",
      ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", workspace, ...args],
      {
        encoding: "utf8",
        env: {
          ...Object.fromEntries(
            Object.entries(process.env).filter(([key]) => !key.startsWith("GIT_")),
          ),
          GIT_NO_REPLACE_OBJECTS: "1",
        },
        stdio: ["ignore", "pipe", "pipe"],
      },
    ).trim();
  if (git("check-ref-format", "--branch", base) !== base || base === `factory-eval/${issueId}`) {
    throw new Error("Provide a valid target branch distinct from the worker branch.");
  }
  const head = `factory-eval/${issueId}`;
  if (git("branch", "--show-current") !== head) {
    throw new Error("Workspace is not on the selected issue's worker branch.");
  }
  if (git("status", "--porcelain=v1", "--untracked-files=all")) {
    throw new Error("Worker workspace has uncommitted changes.");
  }
  if (git("rev-parse", "HEAD") !== commit) {
    throw new Error("Workspace HEAD does not match the reported worker commit.");
  }
  if (git("rev-list", "--parents", "-n", "1", commit) !== `${commit} ${baseCommit}`) {
    throw new Error("Expected one worker commit directly on the approved scratch base.");
  }
  if (git("rev-parse", "HEAD^{tree}") === git("rev-parse", "HEAD^1^{tree}")) {
    throw new Error("Worker commit has no file changes.");
  }

  return {
    commit,
    baseCommit,
    pullRequest: {
      title: `Factory handoff for ${issue}`,
      head,
      base,
      draft: true,
      body: `Linear issue: ${issueUrl}\n\nWorker commit: \`${commit}\`\n\n## Operator-reviewed test evidence\n\n${evidence.trim()}`,
    },
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const { values } = parseArgs({
      options: {
        workspace: { type: "string" },
        "issue-id": { type: "string" },
        "issue-url": { type: "string" },
        base: { type: "string" },
        "base-commit": { type: "string" },
        commit: { type: "string" },
        evidence: { type: "string" },
      },
    });
    const result = prepareHandoff({
      workspace: values.workspace,
      issueId: values["issue-id"],
      issueUrl: values["issue-url"],
      base: values.base,
      baseCommit: values["base-commit"],
      commit: values.commit,
      evidence: values.evidence,
    });
    console.log(JSON.stringify(result, null, 2));
  } catch (error) {
    console.error(
      error.status === undefined
        ? error.message
        : "Git could not inspect the worker workspace or branch.",
    );
    process.exitCode = 1;
  }
}
