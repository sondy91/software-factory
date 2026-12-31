import { pathToFileURL } from "node:url";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { userInfo } from "node:os";
import { reviewableCriteria } from "./review-loop.mjs";

const PROJECT_SLUG = "software-factory-e5edc669c648";
const PROJECT_ID = "eb5a33c5-cf4e-4c51-8c61-fe60d117b537";
const OWNER_ID = "5d1cde63-c19f-4de7-b168-031ea547bee4";
const TEAM_ID = "55b59153-cdcb-427a-aed2-52a5e1c475bb";
const FINSTREL_PROJECT_ID = "febd24ce-f329-488b-9680-172e43e28c09";
const FINSTREL_REPO = "sondy91/finstrel";
const OPT_IN_LABEL = "factory-eval";
const TERMINAL_STATES = new Set(["Done", "Canceled", "Duplicate"]);
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

const DETAILS = `
  id identifier title description
  priority
  state { name }
  assignee { id }
  labels(first: 50) { nodes { name } pageInfo { hasNextPage } }
  inverseRelations(first: 50) {
    nodes { type issue { state { name } } }
    pageInfo { hasNextPage }
  }
`;

const QUERY = `
  query FactoryEvaluationIssue($id: ID!, $projectSlug: String!) {
    issues(filter: {id: {eq: $id}, project: {slugId: {eq: $projectSlug}}}, first: 1) {
      nodes { ${DETAILS} }
    }
  }
`;

const FINSTREL_QUERY = `
  query FactoryFinstrelIssue($id: ID!, $projectId: ID!) {
    issues(filter: {id: {eq: $id}, project: {id: {eq: $projectId}}}, first: 1) {
      nodes { ${DETAILS} project { id } team { id } }
    }
  }
`;

const QUEUE = `
  query FactoryQueue($projectSlug: String!, $after: String) {
    issues(filter: {project: {slugId: {eq: $projectSlug}}}, first: 50, after: $after) {
      nodes { ${DETAILS} priority createdAt }
      pageInfo { hasNextPage endCursor }
    }
  }
`;

const TRANSITION_ISSUE = `
  query FactoryTransitionIssue($id: ID!, $projectSlug: String!) {
    issues(filter: {id: {eq: $id}, project: {slugId: {eq: $projectSlug}}}, first: 1) {
      nodes {
        ${DETAILS}
        project { id }
        team { id states(first: 50) { nodes { id name } pageInfo { hasNextPage } } }
      }
    }
  }
`;

const UPDATE_STATE = `
  mutation FactoryUpdateState($id: String!, $stateId: String!) {
    issueUpdate(id: $id, input: { stateId: $stateId }) {
      success
      issue { id identifier state { id name } assignee { id } team { id } project { id } }
    }
  }
`;

function completeNodes(connection) {
  return connection?.pageInfo?.hasNextPage === false && Array.isArray(connection.nodes)
    ? connection.nodes
    : null;
}

export async function linear(
  query,
  variables,
  token,
  request,
  failure = "Linear did not confirm the requested operation.",
) {
  if (!token?.trim()) {
    throw new Error("Linear credential is missing.");
  }

  let result;
  try {
    const response = await request("https://api.linear.app/graphql", {
      method: "POST",
      headers: { Authorization: token, "Content-Type": "application/json" },
      body: JSON.stringify({ query, variables }),
      redirect: "error",
      signal: AbortSignal.timeout(10_000),
    });
    if (!response.ok) {
      throw new Error("Unexpected HTTP status.");
    }
    result = await response.json();
  } catch {
    throw new Error("Linear request failed. Check connectivity and credential access.");
  }

  if (result?.errors || !result?.data) {
    throw new Error(failure);
  }
  return result.data;
}

async function readIssues(query, variables, token, request) {
  const failure = "Linear did not return a usable issue lookup.";
  const { issues } = await linear(query, variables, token, request, failure);
  if (!Array.isArray(issues?.nodes)) {
    throw new Error(failure);
  }
  return issues;
}

export function blocked(issue) {
  const relations = completeNodes(issue.inverseRelations);
  return (
    !relations ||
    relations.some(
      (relation) =>
        typeof relation?.type !== "string" ||
        !relation.type.trim() ||
        (relation.type.trim().toLowerCase() === "blocks" &&
          !TERMINAL_STATES.has(relation.issue?.state?.name)),
    )
  );
}

export function matchesRun(issue, issueId, identifier) {
  return (
    issue?.id === issueId &&
    issue.identifier === identifier &&
    issue.project?.id === PROJECT_ID &&
    issue.team?.id === TEAM_ID &&
    issue.assignee?.id === OWNER_ID
  );
}

export async function verifyCleanup(
  id,
  key,
  token,
  request = fetch,
  github = readMergedPR,
  compare = compareMain,
  run,
) {
  if (!UUID.test(id) || !/^AS-[0-9]+$/.test(key)) throw new Error("Invalid cleanup identity.");
  const { nodes } = await readIssues(
    TRANSITION_ISSUE,
    { id, projectSlug: PROJECT_SLUG },
    token,
    request,
  );
  const [issue] = nodes;
  const relations = completeNodes(issue?.inverseRelations);
  if (
    nodes.length !== 1 ||
    !matchesRun(issue, id, key) ||
    issue.state?.name !== "Done" ||
    !relations ||
    relations.some(
      (r) =>
        !r?.type?.trim() ||
        (r.type.trim().toLowerCase() === "blocks" && !TERMINAL_STATES.has(r.issue?.state?.name)),
    )
  ) {
    throw new Error("Linear must confirm an unblocked Done issue with matching project and owner.");
  }
  const branch = "factory-eval/" + id;
  const repo = "sondy91/software-factory";
  const prs = github(repo, branch);
  const [pr] = prs;
  const tip = pr?.headRefOid;
  const checks = pr?.statusCheckRollup;
  const link = "Linear issue: https://linear.app/austins-personal-workspace/issue/" + key;
  if (
    prs.length !== 1 ||
    pr.isCrossRepository !== false ||
    pr.headRefName !== branch ||
    pr.baseRefName !== "main" ||
    pr.state !== "MERGED" ||
    !pr.mergedAt ||
    pr.body.split("\n")[0].trim() !== link ||
    !pr.body.includes("Operator-created commit: `" + tip + "`") ||
    !/## Operator-reviewed test evidence\s+\S/.test(pr.body) ||
    !Array.isArray(pr.commits) ||
    !pr.commits.length ||
    pr.commits.at(-1).oid !== tip ||
    !pr.commits.every((c) => /^[0-9a-f]{40}$/.test(c.oid)) ||
    !Array.isArray(pr.latestReviews) ||
    pr.latestReviews.some((r) => r.state === "CHANGES_REQUESTED") ||
    !checks?.some((c) => c.name === "Repository quality" && c.conclusion === "SUCCESS") ||
    !checks.every(
      (c) =>
        c.state === "SUCCESS" ||
        (c.status === "COMPLETED" && ["SUCCESS", "SKIPPED", "NEUTRAL"].includes(c.conclusion)),
    )
  ) {
    throw new Error("Missing unique merged factory PR, exact-head approval or passing checks.");
  }
  const approved = pr.latestReviews.some(
    (r) =>
      r.state === "APPROVED" &&
      r.commit?.oid === tip &&
      Date.parse(r.submittedAt) <= Date.parse(pr.mergedAt),
  );
  const ownerMerge =
    pr.mergedBy?.id === "MDQ6VXNlcjY0MTI3MzM=" &&
    pr.mergedBy.login === "sondy91" &&
    pr.mergedBy.is_bot === false;
  if (!approved && !ownerMerge) throw Error("Missing approval on merged factory PR.");
  // A solo merge or a repair series needs the controller's final, delivered review.
  if (!approved || pr.commits.length > 1) {
    const { requirePass } = await import("./review-loop.mjs");
    if (
      !run?.root ||
      !/^[0-9a-f]{40}$/.test(run.base) ||
      requirePass(run.root, id, key, run.base, tip) !== issue.description
    )
      throw Error("Missing matching independent review for cleanup.");
  }
  const merge = pr.mergeCommit?.oid;
  if (!/^[0-9a-f]{40}$/.test(merge) || compare(repo, merge)?.merge_base_commit?.sha !== merge)
    throw new Error("Merge is absent from current main.");
  return {
    project: PROJECT_ID,
    owner: OWNER_ID,
    issue_id: id,
    issue: key,
    state: "Done",
    blocked: false,
    repo,
    base: "main",
    branch,
    pr: pr.number,
    linked_pr: pr.number,
    checks: "PASS",
    evidence: true,
    approved_head: tip,
    commits: pr.commits.map((c) => c.oid),
    merged: true,
    merge_sha: pr.mergeCommit.oid,
    on_main: true,
  };
}

function compareMain(repo, merge) {
  const env = { ...process.env };
  delete env.LINEAR_API_KEY;
  delete env.GITHUB_TOKEN;
  delete env.GH_TOKEN;
  return JSON.parse(
    execFileSync(
      "gh",
      [
        "api",
        "repos/" + repo + "/compare/" + merge + "...main",
        "--jq",
        "{merge_base_commit: .merge_base_commit}",
      ],
      { env, encoding: "utf8", timeout: 15000, stdio: ["ignore", "pipe", "ignore"] },
    ),
  );
}

function readMergedPR(repo, branch) {
  const env = { ...process.env };
  delete env.LINEAR_API_KEY;
  delete env.GITHUB_TOKEN;
  delete env.GH_TOKEN;
  const fields =
    "number,state,mergedAt,mergedBy,mergeCommit,headRefName,headRefOid,baseRefName,isCrossRepository,body,commits,latestReviews,statusCheckRollup";
  return JSON.parse(
    execFileSync(
      "gh",
      [
        "pr",
        "list",
        "--repo",
        repo,
        "--head",
        branch,
        "--state",
        "all",
        "--limit",
        "2",
        "--json",
        fields,
      ],
      { encoding: "utf8", timeout: 30000, stdio: ["ignore", "pipe", "ignore"], env },
    ),
  );
}

export function confirmPR(id, identifier, base, head, run = execFileSync) {
  const repo = "sondy91/software-factory",
    branch = "factory-eval/" + id;
  const rows = JSON.parse(
    run(
      "gh",
      [
        "pr",
        "list",
        "--repo",
        repo,
        "--state",
        "open",
        "--head",
        branch,
        "--json",
        "headRefName,baseRefName,baseRefOid,headRefOid,isDraft,isCrossRepository,body,statusCheckRollup",
      ],
      {
        encoding: "utf8",
        timeout: 15000,
        stdio: ["ignore", "pipe", "pipe"],
        env: {
          PATH: process.env.PATH,
          HOME: process.env.HOME,
          GH_TOKEN: process.env.GH_TOKEN,
          GITHUB_TOKEN: process.env.GITHUB_TOKEN,
        },
      },
    ),
  );
  const [pr] = rows;
  const checks = pr?.statusCheckRollup;
  if (
    rows.length !== 1 ||
    pr.isDraft !== false ||
    pr.isCrossRepository !== false ||
    pr.headRefName !== branch ||
    pr.baseRefName !== "main" ||
    pr.headRefOid !== head ||
    pr.baseRefOid !== base ||
    !new RegExp(
      "^Linear issue: https://linear[.]app/austins-personal-workspace/issue/" +
        identifier +
        "(?:-[a-z0-9-]+)?\\n",
    ).test(pr.body) ||
    !pr.body.includes("Operator-created commit: `" + head + "`") ||
    !Array.isArray(checks) ||
    !checks.some(
      (c) =>
        c.name === "Repository quality" && c.status === "COMPLETED" && c.conclusion === "SUCCESS",
    ) ||
    !checks.every((c) =>
      c.status === "COMPLETED"
        ? ["SUCCESS", "NEUTRAL", "SKIPPED"].includes(c.conclusion)
        : c.state === "SUCCESS",
    )
  )
    throw Error("A matching ready PR and passing CI are required");
}

export async function verifyIndependentReview(issue, review) {
  if (!review?.root) throw Error("Independent review required");
  const { requirePass } = await import("./review-loop.mjs");
  const { root, base, head } = review;
  if (requirePass(root, issue.id, issue.identifier, base, head) !== issue.description)
    throw Error("Linear criteria changed");
}

export async function reviewCheck(issueId, identifier, review, token, request = fetch) {
  if (!UUID.test(issueId ?? "") || !/^AS-[0-9]+$/.test(identifier ?? ""))
    throw new Error("Invalid review-check issue identity.");
  const { nodes } = await readIssues(
    TRANSITION_ISSUE,
    { id: issueId, projectSlug: PROJECT_SLUG },
    token,
    request,
  );
  const [issue] = nodes;
  if (nodes.length !== 1 || !matchesRun(issue, issueId, identifier)) {
    throw new Error("Linear issue identity, project or owner does not match the run.");
  }
  await verifyIndependentReview(issue, review);
  return "Independent review verified";
}

export async function transition(
  issueId,
  identifier,
  action,
  readToken,
  writeToken,
  request = fetch,
  review,
) {
  if (!UUID.test(issueId ?? "") || !/^AS-[0-9]+$/.test(identifier ?? "")) {
    throw new Error("Invalid transition issue identity.");
  }
  if (!["claim", "review", "requeue"].includes(action))
    throw new Error("Invalid transition action.");

  const claim = action === "claim";
  const requeue = action === "requeue";
  const from = claim ? "Todo" : "In Progress";
  const to = claim ? "In Progress" : requeue ? "Todo" : "In Review";
  const { nodes } = await readIssues(
    TRANSITION_ISSUE,
    { id: issueId, projectSlug: PROJECT_SLUG },
    readToken,
    request,
  );
  const [issue] = nodes;
  if (nodes.length !== 1 || !matchesRun(issue, issueId, identifier)) {
    throw new Error("Linear issue identity, project or owner does not match the run.");
  }

  const synchronized = !claim && issue.state?.name === to;
  if (
    (!synchronized && issue.state?.name !== from) ||
    blocked(issue) ||
    (claim && (eligibility(issue, "queue").length !== 0 || modelChanged(issue))) ||
    (requeue && eligibility({ ...issue, state: { name: "Todo" } }, "queue").length !== 0)
  ) {
    throw new Error("Linear issue no longer meets the transition requirements.");
  }
  const targets = completeNodes(issue.team.states)?.filter((state) => state?.name === to);
  if (targets?.length !== 1 || !UUID.test(targets[0]?.id ?? "")) {
    throw new Error("Could not verify the target Linear workflow state.");
  }
  const stateId = targets[0].id;
  if (action === "review") {
    await verifyIndependentReview(issue, review);
    confirmPR(issueId, identifier, review.base, review.head);
  }
  if (synchronized) return to;
  const { issueUpdate } = await linear(UPDATE_STATE, { id: issueId, stateId }, writeToken, request);
  const updated = issueUpdate?.issue;
  if (
    issueUpdate?.success !== true ||
    !matchesRun(updated, issueId, identifier) ||
    updated.state?.id !== stateId ||
    updated.state?.name !== to
  ) {
    throw new Error("Linear did not acknowledge the expected state change. Reconcile the run.");
  }
  return to;
}

// The issue of a run that is still being delivered, with its Backlog state.
export async function activeIssue(issueId, identifier, token, request = fetch) {
  if (!UUID.test(issueId ?? "") || !/^AS-[0-9]+$/.test(identifier ?? ""))
    throw new Error("Invalid issue identity.");
  const { nodes } = await readIssues(
    TRANSITION_ISSUE,
    { id: issueId, projectSlug: PROJECT_SLUG },
    token,
    request,
  );
  const [issue] = nodes;
  if (nodes.length !== 1 || !matchesRun(issue, issueId, identifier))
    throw new Error("Linear issue identity, project or owner does not match the run.");
  if (issue.state?.name !== "In Progress" || blocked(issue))
    throw new Error("The Linear issue is blocked or no longer In Progress.");
  const targets = completeNodes(issue.team.states)?.filter((state) => state?.name === "Backlog");
  return {
    title: issue.title,
    description: issue.description,
    scope: { teamId: TEAM_ID, projectId: PROJECT_ID, assigneeId: OWNER_ID },
    backlog: targets?.length === 1 && UUID.test(targets[0]?.id ?? "") ? targets[0].id : null,
  };
}

function keychainWriteKey() {
  return execFileSync(
    "/usr/bin/security",
    [
      "find-generic-password",
      "-a",
      userInfo().username,
      "-s",
      "software-factory-linear-write",
      "-w",
    ],
    { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 5000 },
  );
}

export function controllerWriteKey(configuredKey, readKeychain = keychainWriteKey) {
  try {
    const override = readKeychain()?.trim();
    if (override) return override;
  } catch {
    // The Keychain override is optional when the configured key can write.
  }
  const key = configuredKey?.trim();
  if (key) return key;
  throw new Error("Configure LINEAR_API_KEY with read and write access to team AS.");
}

// Labels that select a local model. Keep in step with FactoryModels.model_labels/1.
export function modelLabels(labels) {
  const names = (labels ?? [])
    .filter((name) => typeof name === "string")
    .map((name) => name.trim().toLowerCase())
    .filter((name) => /^model[-_:\/]/.test(name));
  return [...new Set(names)];
}
const issueModels = (issue) =>
  modelLabels((completeNodes(issue.labels) ?? []).map((label) => label?.name));

// The controller binds its model choice so a later label edit cannot change it.
function modelChanged(issue) {
  const bound = process.env.FACTORY_MODEL_LABEL;
  if (!bound) return false;
  const found = issueModels(issue);
  return bound === "hosted" ? found.length > 0 : found.length !== 1 || found[0] !== bound;
}
const modelDrift = "The model label changed after selection.";

export async function preflight(issueId, token, request = fetch, mode = "manual") {
  if (!UUID.test(issueId ?? "")) {
    throw new Error("Pass the Linear UUID of the selected evaluation issue.");
  }
  if (mode !== "manual" && mode !== "queue") throw new Error("Invalid preflight mode.");
  const { nodes } = await readIssues(
    QUERY,
    { id: issueId, projectSlug: PROJECT_SLUG },
    token,
    request,
  );
  const [issue] = nodes;
  if (nodes.length !== 1 || issue?.id !== issueId.toLowerCase()) {
    throw new Error("The selected issue was not found in the Software Factory project.");
  }

  const reasons = eligibility(issue, mode);
  if (mode === "queue" && modelChanged(issue)) reasons.push(modelDrift);
  return { issue: issue.identifier, eligible: reasons.length === 0, reasons };
}

function hasAcceptanceCriteria(description) {
  if (typeof description !== "string" || Buffer.byteLength(description) > 8_000) return false;
  const lines = description.split(/\r?\n/);
  const heading = /^[ \t]*(?:#{1,6}[ \t]+)?Acceptance criteria(?:[ \t]*:[ \t]*|[ \t]+|$)(.*)$/i;
  for (let index = 0; index < lines.length; index++) {
    const match = heading.exec(lines[index]);
    if (!match) continue;
    const contents = [match[1]];
    for (
      let next = index + 1;
      next < lines.length && !/^[ \t]*#{1,6}[ \t]+/.test(lines[next]);
      next++
    ) {
      contents.push(lines[next]);
    }
    return contents.some((line) => {
      const text = line.replace(/^[ \t]*(?:[-*+]|\d+[.)])[ \t]*(?:\[[ xX]\][ \t]*)?/, "").trim();
      return /[\p{L}\p{N}]/u.test(text);
    });
  }
  return false;
}

// Read-only tracker check for a single Finstrel issue. This is not a claim,
// repository verification, dispatch authorization, or publication gate.
async function finstrelTrackerDetails(issueId, token, request) {
  if (!UUID.test(issueId ?? "")) throw new Error("Pass the selected Finstrel issue UUID.");
  const { nodes } = await readIssues(
    FINSTREL_QUERY,
    { id: issueId, projectId: FINSTREL_PROJECT_ID },
    token,
    request,
  );
  const [issue] = nodes;
  if (
    nodes.length !== 1 ||
    issue?.id !== issueId.toLowerCase() ||
    issue.project?.id !== FINSTREL_PROJECT_ID ||
    issue.team?.id !== TEAM_ID ||
    !/^AS-[0-9]+$/.test(issue.identifier ?? "")
  )
    throw new Error("The selected issue does not match the Finstrel project and team.");
  const reasons = eligibility(issue, "manual");
  if (!hasAcceptanceCriteria(issue.description))
    reasons.push(
      "Issue needs explicit acceptance criteria and a description of at most 8,000 bytes.",
    );
  return { issue, reasons };
}

export async function finstrelTrackerPreflight(issueId, token, request = fetch) {
  const { issue, reasons } = await finstrelTrackerDetails(issueId, token, request);
  return { issue: issue.identifier, trackerEligible: reasons.length === 0, reasons };
}

function finstrelCriteria(description) {
  const lines = description.replaceAll("\r\n", "\n").split("\n");
  const headings = lines.flatMap((line, index) => {
    const match = /^ {0,3}(#{1,6})[ \t]+Acceptance criteria[ \t]*:?[ \t]*$/i.exec(line);
    return match ? [{ index, level: match[1].length }] : [];
  });
  if (headings.length !== 1)
    throw new Error("Finstrel acceptance criteria must use one checklist heading.");
  const items = [];
  for (const line of lines.slice(headings[0].index + 1)) {
    const heading = /^ {0,3}(#{1,6})(?:[ \t]|$)/.exec(line);
    if (heading) {
      if (heading[1].length <= headings[0].level) break;
      throw new Error("Finstrel acceptance criteria must not contain nested headings.");
    }
    if (!line.trim()) continue;
    if (/^[ \t]+(?:[-*+]|\d+[.)])[ \t]+/.test(line))
      throw new Error("Finstrel acceptance criteria must not contain nested lists.");
    const bullet = /^ {0,3}(?:[-*+]|\d+[.)])[ \t]+(\S.*)$/.exec(line);
    if (bullet) items.push(bullet[1].replace(/^\[[ xX]\][ \t]*/, "").trim());
    else if (items.length && /^[ \t]+\S/.test(line)) items[items.length - 1] += " " + line.trim();
    else throw new Error("Finstrel acceptance criteria must be an unambiguous checklist.");
  }
  if (
    !items.length ||
    items.length > 20 ||
    items.some((item) => !item || Buffer.byteLength(item) > 2000)
  )
    throw new Error("Finstrel acceptance checklist is missing or too large.");
  return items;
}

function readFinstrelMain() {
  const env = {
    PATH: process.env.PATH || "/usr/bin:/bin",
    HOME: process.env.HOME || "",
    GIT_CONFIG_NOSYSTEM: "1",
    GIT_CONFIG_GLOBAL: "/dev/null",
    GIT_TERMINAL_PROMPT: "0",
    GIT_SSH_COMMAND: "ssh -o BatchMode=yes -o StrictHostKeyChecking=yes",
  };
  if (process.env.SSH_AUTH_SOCK) env.SSH_AUTH_SOCK = process.env.SSH_AUTH_SOCK;
  try {
    const output = execFileSync(
      "git",
      ["ls-remote", "--refs", "git@github.com:sondy91/finstrel.git", "refs/heads/main"],
      { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 15_000, env },
    );
    const match = /^([0-9a-f]{40})\trefs\/heads\/main\n?$/.exec(output);
    if (match) return match[1];
  } catch {
    // Do not expose transport output or credentials.
  }
  throw new Error("Cannot verify Finstrel main; no dispatch is authorized.");
}

// Read-only target check. Call again after acquiring an exclusive claim;
// this alone does not claim, launch a worker, or authorize publication.
export async function finstrelTargetPreflight(
  target,
  token,
  request = fetch,
  readMain = readFinstrelMain,
) {
  if (
    target?.repo !== FINSTREL_REPO ||
    target?.base !== "main" ||
    !/^[0-9a-f]{40}$/.test(target?.baseSha ?? "") ||
    !/^AS-[0-9]+$/.test(target?.issueKey ?? "")
  )
    throw new Error("Invalid Finstrel repository, base, or selected issue.");
  const tracker = await finstrelTrackerDetails(target.issueId, token, request);
  if (tracker.reasons.length || tracker.issue.identifier !== target.issueKey)
    throw new Error("The selected Finstrel issue is not eligible or does not match.");
  const criteriaSha256 = createHash("sha256")
    .update(JSON.stringify(finstrelCriteria(tracker.issue.description)))
    .digest("hex");
  const remoteBase = await readMain();
  if (remoteBase !== target.baseSha)
    throw new Error("Finstrel main changed or could not be verified; refresh before claiming.");
  return {
    project: FINSTREL_PROJECT_ID,
    owner: OWNER_ID,
    issueId: target.issueId.toLowerCase(),
    issue: tracker.issue.identifier,
    repo: FINSTREL_REPO,
    base: "main",
    baseSha: remoteBase,
    criteriaSha256,
  };
}

export async function adoptionLookup(identifier, token, request = fetch) {
  if (!/^AS-[0-9]+$/.test(identifier ?? ""))
    throw new Error("Pass an issue identifier like AS-123.");
  const { issue } = await linear(
    `query FactoryAdoptionLookup($id: String!) { issue(id: $id) { ${DETAILS} url project { id } team { id } } }`,
    { id: identifier },
    token,
    request,
    "Linear did not return a usable issue lookup.",
  );
  if (
    !UUID.test(issue?.id ?? "") ||
    issue.identifier !== identifier ||
    issue.project?.id !== PROJECT_ID
  )
    throw new Error("The selected issue was not found in the Software Factory project.");
  return {
    id: issue.id,
    issue: issue.identifier,
    title: issue.title,
    state: issue.state?.name,
    assignee: issue.assignee?.id ?? null,
    labels: (completeNodes(issue.labels) ?? []).map((label) => label.name),
    blocked: blocked(issue),
    description: typeof issue.description === "string" ? issue.description : "",
  };
}

export async function lookup(identifier, token, request = fetch) {
  if (!/^AS-[0-9]+$/.test(identifier ?? ""))
    throw new Error("Pass an issue identifier like AS-123.");
  const { issue } = await linear(
    `query FactoryLookup($id: String!) { issue(id: $id) { ${DETAILS} url project { id } team { id } } }`,
    { id: identifier },
    token,
    request,
    "Linear did not return a usable issue lookup.",
  );
  if (
    !UUID.test(issue?.id ?? "") ||
    issue.identifier !== identifier ||
    issue.project?.id !== PROJECT_ID
  )
    throw new Error("The selected issue was not found in the Software Factory project.");
  return {
    id: issue.id,
    issue: issue.identifier,
    title: issue.title,
    url: issue.url,
    state: issue.state?.name,
    ...(Number.isInteger(issue.priority) ? { priority: issue.priority } : {}),
    labels: (completeNodes(issue.labels) ?? []).map((label) => label.name),
    reasons: eligibility(issue, "queue"),
  };
}

function eligibility(issue, mode) {
  const labelName = mode === "queue" ? "factory-run" : OPT_IN_LABEL;
  const reasons = [];
  if (issue.state?.name !== "Todo") {
    reasons.push("Issue must be in Todo.");
  }
  if (issue.assignee?.id !== OWNER_ID) {
    reasons.push("Issue must be assigned to Austin Sonderman.");
  }
  if (typeof issue.description !== "string" || !issue.description.trim()) {
    reasons.push("Issue must have a description. Review its acceptance criteria separately.");
  }
  if (mode === "queue" && !hasAcceptanceCriteria(issue.description)) {
    reasons.push(
      "Issue needs explicit acceptance criteria and a description of at most 8,000 bytes.",
    );
  }
  if (
    mode === "queue" &&
    process.env.FACTORY_AUTO_DELIVER === "1" &&
    typeof issue.description === "string" &&
    issue.description.trim()
  ) {
    try {
      reviewableCriteria(issue.description);
    } catch (error) {
      reasons.push(
        error.message === "Unsafe criterion text"
          ? "The description has text the reviewer treats as sensitive."
          : 'The reviewer needs one "## Acceptance criteria" heading followed by 1 to 20 bullets.',
      );
    }
  }
  const labels = completeNodes(issue.labels);
  if (
    !labels?.some(
      (label) => typeof label?.name === "string" && label.name.trim().toLowerCase() === labelName,
    )
  ) {
    reasons.push(`Issue must have a verified ${labelName} opt-in label.`);
  }
  if (blocked(issue)) {
    reasons.push("Issue has an unresolved blocker or incomplete relation data.");
  }

  return reasons;
}

export async function queueCandidates(token, request = fetch) {
  const rows = [];
  const seen = new Set();
  let after = null;

  for (let page = 0; page < 10; page++) {
    const { nodes, pageInfo } = await readIssues(
      QUEUE,
      { projectSlug: PROJECT_SLUG, after },
      token,
      request,
    );
    for (const issue of nodes) {
      if (
        !UUID.test(issue?.id ?? "") ||
        !/^AS-[0-9]+$/.test(issue?.identifier ?? "") ||
        seen.has(issue.id)
      ) {
        throw new Error("Linear returned an invalid or duplicate queue identity.");
      }
      seen.add(issue.id);
      const reasons = eligibility(issue, "queue");
      const created = Date.parse(issue.createdAt);
      if (!Number.isFinite(created) || ![0, 1, 2, 3, 4].includes(issue.priority)) {
        reasons.push("Issue has incomplete queue ordering data.");
      }
      rows.push({
        id: issue.id,
        issue: issue.identifier,
        state: issue.state?.name,
        title: issue.title,
        reasons,
        labels: issueModels(issue),
        created,
        priority: issue.priority,
      });
    }
    if (pageInfo?.hasNextPage === false) {
      return rows
        .sort(
          (a, b) =>
            (a.priority || 5) - (b.priority || 5) ||
            a.created - b.created ||
            a.id.localeCompare(b.id),
        )
        .map(({ id, issue, title, reasons, labels, state, priority }) => ({
          id,
          issue,
          reasons,
          ...(Number.isInteger(priority) ? { priority } : {}),
          ...(typeof state === "string" && state ? { state } : {}),
          ...(labels.length ? { labels } : {}),
          ...(typeof title === "string" && title.trim() ? { title } : {}),
        }));
    }
    if (
      pageInfo?.hasNextPage !== true ||
      typeof pageInfo.endCursor !== "string" ||
      !pageInfo.endCursor ||
      pageInfo.endCursor === after
    ) {
      throw new Error("Linear returned incomplete queue pagination.");
    }
    after = pageInfo.endCursor;
  }
  throw new Error("Queue lookup exceeded its 500-issue limit; nothing was dispatched.");
}

// Titles for display only. Issues outside the project are left out.
export async function titles(ids, token, request = fetch) {
  if (!ids.length || ids.length > 100 || !ids.every((id) => UUID.test(id)))
    throw new Error("Pass 1 to 100 issue UUIDs.");
  const { nodes } = await readIssues(
    `query FactoryTitles($ids: [ID!], $projectSlug: String!) {
      issues(filter: {id: {in: $ids}, project: {slugId: {eq: $projectSlug}}}, first: 100, includeArchived: true) {
        nodes { id identifier title }
      }
    }`,
    { ids, projectSlug: PROJECT_SLUG },
    token,
    request,
  );
  return Object.fromEntries(
    nodes
      .filter((n) => /^AS-[0-9]+$/.test(n?.identifier ?? "") && typeof n.title === "string")
      .map((n) => [n.identifier, n.title]),
  );
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const [, , value, mode, ...extra] = process.argv;
    if (value === "--cleanup" && mode && extra.length === 3) {
      console.log(
        JSON.stringify(
          await verifyCleanup(
            mode,
            extra[0],
            process.env.LINEAR_API_KEY,
            fetch,
            readMergedPR,
            compareMain,
            { root: extra[1], base: extra[2] },
          ),
        ),
      );
    } else if (value === "--require-writer" && !mode) {
      controllerWriteKey(process.env.LINEAR_API_KEY);
    } else if (value === "--review-check" && mode && extra.length === 4) {
      console.log(
        await reviewCheck(
          mode,
          extra[0],
          { root: extra[1], base: extra[2], head: extra[3] },
          controllerWriteKey(process.env.LINEAR_API_KEY),
        ),
      );
    } else if (
      (((value === "--claim" || value === "--requeue") && extra.length === 1) ||
        (value === "--review" && extra.length === 4)) &&
      mode
    ) {
      const writeKey = controllerWriteKey(process.env.LINEAR_API_KEY);
      console.log(
        await transition(
          mode,
          extra[0],
          value.slice(2),
          process.env.LINEAR_API_KEY || writeKey,
          writeKey,
          fetch,
          { root: extra[1], base: extra[2], head: extra[3] },
        ),
      );
    } else if (value === "--finstrel-target" && mode && extra.length === 2) {
      console.log(
        JSON.stringify(
          await finstrelTargetPreflight(
            {
              issueId: mode,
              issueKey: extra[0],
              repo: FINSTREL_REPO,
              base: "main",
              baseSha: extra[1],
            },
            process.env.LINEAR_API_KEY,
          ),
        ),
      );
    } else if (value === "--finstrel" && mode && extra.length === 0) {
      const result = await finstrelTrackerPreflight(mode, process.env.LINEAR_API_KEY);
      console.log(JSON.stringify(result, null, 2));
      process.exitCode = result.trackerEligible ? 0 : 1;
    } else if (value === "--description" && mode && extra.length === 0) {
      const { nodes } = await readIssues(
        QUERY,
        { id: mode, projectSlug: PROJECT_SLUG },
        process.env.LINEAR_API_KEY,
        fetch,
      );
      const [issue] = nodes;
      if (nodes.length !== 1 || issue?.id !== mode.toLowerCase()) {
        throw new Error("Issue not found in the Software Factory project.");
      }
      console.log(
        JSON.stringify({
          issue: issue.identifier,
          title: issue.title,
          description: issue.description,
        }),
      );
    } else if (value === "--adoption" && mode && extra.length === 0) {
      console.log(JSON.stringify(await adoptionLookup(mode, process.env.LINEAR_API_KEY)));
    } else if (value === "--lookup" && mode && extra.length === 0) {
      console.log(JSON.stringify(await lookup(mode, process.env.LINEAR_API_KEY)));
    } else if (value === "--titles" && mode) {
      console.log(JSON.stringify(await titles([mode, ...extra], process.env.LINEAR_API_KEY)));
    } else if (value === "--queue" && !mode) {
      console.log(JSON.stringify(await queueCandidates(process.env.LINEAR_API_KEY)));
    } else {
      if (!value || extra.length || (mode && mode !== "--queue-mode")) {
        throw new Error(
          "Usage: node scripts/factory-preflight.mjs <issue-uuid> [--queue-mode], --finstrel <issue-uuid>, --finstrel-target <issue-uuid> <issue-key> <main-sha>, or --queue",
        );
      }
      const result = await preflight(
        value,
        process.env.LINEAR_API_KEY,
        fetch,
        mode ? "queue" : "manual",
      );
      console.log(JSON.stringify(result, null, 2));
      process.exitCode = result.eligible ? 0 : 1;
    }
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
