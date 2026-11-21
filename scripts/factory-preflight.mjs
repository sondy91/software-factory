import { pathToFileURL } from "node:url";

const PROJECT_SLUG = "software-factory-e5edc669c648";
const OWNER_ID = "5d1cde63-c19f-4de7-b168-031ea547bee4";
const OPT_IN_LABEL = "factory-eval";
const TERMINAL_STATES = new Set(["Done", "Canceled", "Duplicate"]);
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

const DETAILS = `
  id identifier description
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

const QUEUE = `
  query FactoryQueue($projectSlug: String!, $after: String) {
    issues(filter: {project: {slugId: {eq: $projectSlug}}}, first: 50, after: $after) {
      nodes { ${DETAILS} priority createdAt }
      pageInfo { hasNextPage endCursor }
    }
  }
`;

function completeNodes(connection) {
  return connection?.pageInfo?.hasNextPage === false && Array.isArray(connection.nodes)
    ? connection.nodes
    : null;
}

async function readIssues(query, variables, token, request) {
  if (!token?.trim()) {
    throw new Error("Set LINEAR_API_KEY to a read-only evaluation credential.");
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

  const nodes = result?.data?.issues?.nodes;
  if (result?.errors || !Array.isArray(nodes)) {
    throw new Error("Linear did not return a usable issue lookup.");
  }
  return result.data.issues;
}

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
  return { issue: issue.identifier, eligible: reasons.length === 0, reasons };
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
  if (
    mode === "queue" &&
    (typeof issue.description !== "string" ||
      Buffer.byteLength(issue.description) > 8_000 ||
      !/^\s*(?:#{1,6}\s+)?Acceptance criteria\s*:?\s+\S/im.test(issue.description))
  ) {
    reasons.push(
      "Issue needs explicit acceptance criteria and a description of at most 8,000 bytes.",
    );
  }
  const labels = completeNodes(issue.labels);
  if (
    !labels?.some(
      (label) => typeof label?.name === "string" && label.name.trim().toLowerCase() === labelName,
    )
  ) {
    reasons.push(`Issue must have a verified ${labelName} opt-in label.`);
  }
  const relations = completeNodes(issue.inverseRelations);
  if (
    !relations ||
    relations.some(
      (relation) =>
        typeof relation?.type !== "string" ||
        !relation.type.trim() ||
        (relation.type.trim().toLowerCase() === "blocks" &&
          !TERMINAL_STATES.has(relation.issue?.state?.name)),
    )
  ) {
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
        reasons,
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
        .map(({ id, issue, reasons }) => ({ id, issue, reasons }));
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

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const [, , value, mode, ...extra] = process.argv;
    if (value === "--queue" && !mode) {
      console.log(JSON.stringify(await queueCandidates(process.env.LINEAR_API_KEY)));
    } else {
      if (!value || extra.length || (mode && mode !== "--queue-mode")) {
        throw new Error(
          "Usage: node scripts/factory-preflight.mjs <issue-uuid> [--queue-mode] or --queue",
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
