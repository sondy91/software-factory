// Linear side of automatic repair (ADR 0010): confirm a run may be repaired,
// and record the findings left when the review loop ends.
import { randomUUID } from "node:crypto";
import { readFileSync, realpathSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { activeIssue, controllerWriteKey, linear, matchesRun } from "./factory-preflight.mjs";
import {
  REPAIR_ROUNDS,
  blocks,
  claim,
  findingDetails,
  messages,
  nextStep,
  reviewableCriteria,
} from "./review-loop.mjs";

const read = (root, name) => JSON.parse(readFileSync(join(root, name), "utf8"));
const link = "https://linear.app/austins-personal-workspace/issue/";

function requireThat(ok, message) {
  if (!ok) throw Error(message);
}

// The latest round, once its comments are posted and nothing is in flight.
function settled(root) {
  const meta = read(root, "run.json");
  const state = read(root, "independent-review.json");
  const input = read(root, "review-input.json");
  const last = state.rounds?.at(-1);
  requireThat(
    state.id === meta.issue_id &&
      state.issue === meta.issue_key &&
      last?.controller &&
      last.report &&
      last.head === input.head &&
      last.base === meta.base_sha &&
      !state.pending &&
      !state.attempt &&
      !state.interrupted &&
      state.thread &&
      last.comments.length === messages(last).length,
    "The review ledger has no settled round",
  );
  return { meta, state, input, last };
}

async function current(meta, input, token, request) {
  const issue = await activeIssue(meta.issue_id, meta.issue_key, token, request);
  requireThat(issue.description === input.criteria, "Linear criteria changed");
  return issue;
}

// What the repair worker has to fix.
export async function repairBrief(root, { token, request = fetch } = {}) {
  const { meta, state, input, last } = settled(root);
  requireThat(nextStep(state, 0) === "repair", "This review does not call for a repair");
  const issue = await current(meta, input, token, request);
  const { findings } = last.report;
  return {
    title: issue.title,
    criteria: input.criteria,
    head: last.head,
    blocking: findings.filter(blocks),
    optional: findings.filter((f) => !blocks(f)),
  };
}

const line = (value, max) => {
  const flat = String(value ?? "")
    .replace(/\s+/g, " ")
    .trim();
  return flat.length > max ? flat.slice(0, max - 3).trimEnd() + "..." : flat;
};

export function followupText({ issue, title, pr, findings, rounds, passed, why }) {
  const count = rounds === 1 ? "one review round" : `${rounds} review rounds`;
  const reason = passed
    ? `The independent review of ${issue} passed after ${count} with optional findings left.`
    : why
      ? `Automatic repair of ${issue} stopped after ${count}. ${claim(why, 400)}`
      : rounds >= REPAIR_ROUNDS
        ? `Automatic repair of ${issue} reached its limit of ${REPAIR_ROUNDS} review rounds.`
        : `The independent review of ${issue} stopped after ${count}.`;
  const outcome = passed
    ? "The pull request goes on to be marked ready."
    : "The pull request stays a draft and the issue stays In Progress.";
  const details = findingDetails({ findings }).join("\n\n");

  // Keep the description small enough for the queue to accept later.
  const describe = (shown) => {
    const criteria = shown.map(
      (f) =>
        `- ${f.id} (${line(f.location, 80)}): ${line(f.fix, 300)} Check: ${line(f.verify, 150)}`,
    );
    const context = shown.map((f) => `- ${f.id} (${f.severity}): ${line(f.problem, 250)}`);
    if (findings.length > shown.length)
      context.push(
        `- ${findings.length - shown.length} more findings are in the review on ${issue}.`,
      );
    return [
      `${reason} ${outcome}`,
      `Original issue: [${issue}](${link}${issue})\n\nPull request: [the reviewed pull request](${pr})`,
      "## Remaining findings",
      context.join("\n"),
      "## Acceptance criteria",
      criteria.join("\n"),
    ].join("\n\n");
  };
  let shown = findings.slice(0, 10);
  let description = describe(shown);
  while (Buffer.byteLength(description) > 7500 && shown.length > 1) {
    shown = shown.slice(0, -1);
    description = describe(shown);
  }
  reviewableCriteria(description);

  return {
    title: line(`Address review findings from ${issue}: ${title}`, 120),
    description,
    priority: passed ? 4 : 2,
    comment: (created) =>
      `**Controller · follow-up**\n\n${reason} ${outcome}\n\n${details}\n\nRemaining findings are tracked in [${created}](${link}${created}).`,
  };
}

export async function createFollowup(root, { pr, why }, { token, request = fetch } = {}) {
  const { meta, state, input, last } = settled(root);
  const step = nextStep(state, 0);
  requireThat(
    step === "followup" || (step === "repair" && typeof why === "string" && why.trim()),
    "This review needs no follow-up",
  );
  requireThat(
    /^https:\/\/github\.com\/sondy91\/software-factory\/pull\/[0-9]+$/.test(pr ?? ""),
    "Invalid pull request address",
  );
  const issue = await current(meta, input, token, request);
  requireThat(issue.backlog, "Could not verify the Backlog state in Linear.");
  const text = followupText({
    issue: meta.issue_key,
    title: issue.title,
    pr,
    findings: last.report.findings,
    rounds: state.rounds.filter((r) => r.report).length,
    passed: last.decision === "pass",
    why,
  });

  // Record every ID before the first write, so an uncertain result can be found.
  const file = join(root, "followup.json");
  const record = {
    id: randomUUID(),
    relation: randomUUID(),
    comment: randomUUID(),
    head: last.head,
    status: "started",
  };
  writeFileSync(file, JSON.stringify(record), { mode: 0o600, flag: "wx", flush: true });
  const save = (changes) => {
    Object.assign(record, changes);
    const tmp = file + "." + randomUUID();
    writeFileSync(tmp, JSON.stringify(record), { mode: 0o600, flag: "wx", flush: true });
    renameSync(tmp, file);
  };

  const { issueCreate } = await linear(
    `mutation FollowupIssue($input:IssueCreateInput!){issueCreate(input:$input){success issue{id identifier state{id name} assignee{id} team{id} project{id} labels(first:10){nodes{name}}}}}`,
    {
      input: {
        id: record.id,
        ...issue.scope,
        stateId: issue.backlog,
        labelIds: [],
        title: text.title,
        description: text.description,
        priority: text.priority,
      },
    },
    token,
    request,
    "Linear did not create the follow-up issue. Check that the writer key may create issues.",
  );
  const created = issueCreate?.issue;
  requireThat(
    issueCreate?.success === true &&
      /^AS-[0-9]+$/.test(created?.identifier ?? "") &&
      matchesRun(created, record.id, created.identifier) &&
      created.state?.id === issue.backlog &&
      created.labels?.nodes?.length === 0,
    "Linear did not confirm the follow-up issue. Reconcile followup.json.",
  );
  save({ issue: created.identifier, url: link + created.identifier, status: "created" });

  const { issueRelationCreate } = await linear(
    `mutation FollowupRelation($input:IssueRelationCreateInput!){issueRelationCreate(input:$input){success issueRelation{id type}}}`,
    {
      input: {
        id: record.relation,
        type: "related",
        issueId: record.id,
        relatedIssueId: meta.issue_id,
      },
    },
    token,
    request,
  );
  requireThat(
    issueRelationCreate?.success === true && issueRelationCreate.issueRelation?.type === "related",
    `Linear did not confirm the relation for ${created.identifier}. Reconcile followup.json.`,
  );
  save({ status: "related" });

  await current(meta, input, token, request);
  const { commentCreate } = await linear(
    `mutation FollowupComment($input:CommentCreateInput!){commentCreate(input:$input){success comment{id body issue{id} parent{id}}}}`,
    {
      input: {
        id: record.comment,
        issueId: meta.issue_id,
        parentId: state.thread,
        body: text.comment(created.identifier),
      },
    },
    token,
    request,
  );
  // Linear may rewrite links, so match the receipt by its ID and the issue it names.
  const posted = commentCreate?.comment;
  requireThat(
    commentCreate?.success === true &&
      posted?.id === record.comment &&
      posted.issue?.id === meta.issue_id &&
      posted.parent?.id === state.thread &&
      typeof posted.body === "string" &&
      posted.body.includes(created.identifier),
    `Linear did not confirm the comment about ${created.identifier}. Reconcile followup.json.`,
  );
  save({ status: "done" });
  return { issue: record.issue, url: record.url };
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const [mode, root, extra] = process.argv.slice(2);
  try {
    const token = controllerWriteKey(process.env.LINEAR_API_KEY);
    let result;
    if (mode === "brief") result = await repairBrief(root, { token });
    else if (mode === "create")
      result = await createFollowup(root, JSON.parse(readFileSync(extra, "utf8")), { token });
    else throw Error("Use brief <run> or create <run> <facts>");
    console.log(JSON.stringify(result));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
