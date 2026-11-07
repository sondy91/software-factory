import { pathToFileURL } from "node:url";

const PROJECT_SLUG = "software-factory-e5edc669c648";
const OWNER_ID = "5d1cde63-c19f-4de7-b168-031ea547bee4";
const OPT_IN_LABEL = "factory-eval";
const TERMINAL_STATES = new Set(["Done", "Canceled", "Duplicate"]);
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

const QUERY = `
  query FactoryEvaluationIssue($id: ID!, $projectSlug: String!) {
    issues(filter: {id: {eq: $id}, project: {slugId: {eq: $projectSlug}}}, first: 1) {
      nodes {
        id
        identifier
        description
        state { name }
        assignee { id }
        labels(first: 50) {
          nodes { name }
          pageInfo { hasNextPage }
        }
        inverseRelations(first: 50) {
          nodes {
            type
            issue { state { name } }
          }
          pageInfo { hasNextPage }
        }
      }
    }
  }
`;

function completeNodes(connection) {
  return connection?.pageInfo?.hasNextPage === false && Array.isArray(connection.nodes)
    ? connection.nodes
    : null;
}

export async function preflight(issueId, token, request = fetch) {
  if (!UUID.test(issueId ?? "")) {
    throw new Error("Pass the Linear UUID of the selected evaluation issue.");
  }
  if (!token?.trim()) {
    throw new Error("Set LINEAR_API_KEY to a read-only evaluation credential.");
  }

  let result;
  try {
    const response = await request("https://api.linear.app/graphql", {
      method: "POST",
      headers: { Authorization: token, "Content-Type": "application/json" },
      body: JSON.stringify({ query: QUERY, variables: { id: issueId, projectSlug: PROJECT_SLUG } }),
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
  const [issue] = nodes;
  if (nodes.length !== 1 || issue?.id !== issueId.toLowerCase()) {
    throw new Error("The selected issue was not found in the Software Factory project.");
  }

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
  const labels = completeNodes(issue.labels);
  if (
    !labels?.some(
      (label) =>
        typeof label?.name === "string" && label.name.trim().toLowerCase() === OPT_IN_LABEL,
    )
  ) {
    reasons.push("Issue must have a verified factory-eval opt-in label.");
  }
  const relations = completeNodes(issue.inverseRelations);
  if (
    !relations ||
    relations.some(
      (relation) =>
        typeof relation?.type !== "string" ||
        (relation.type.trim().toLowerCase() === "blocks" &&
          !TERMINAL_STATES.has(relation.issue?.state?.name)),
    )
  ) {
    reasons.push("Issue has an unresolved blocker or incomplete relation data.");
  }

  return { issue: issue.identifier, eligible: reasons.length === 0, reasons };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    if (process.argv.length !== 3) {
      throw new Error("Usage: node scripts/factory-preflight.mjs <linear-issue-uuid>");
    }
    const result = await preflight(process.argv[2], process.env.LINEAR_API_KEY);
    console.log(JSON.stringify(result, null, 2));
    process.exitCode = result.eligible ? 0 : 1;
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
