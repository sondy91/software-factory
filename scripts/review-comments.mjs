import { blocked, linear, controllerWriteKey, matchesRun } from "./factory-preflight.mjs";

export async function prepareComment(
  state,
  request = fetch,
  token = controllerWriteKey(process.env.LINEAR_API_KEY),
) {
  const { issue } = await linear(
    `query ReviewIssue($id:String!){issue(id:$id){id identifier description inverseRelations(first:50){nodes{type issue{state{name}}} pageInfo{hasNextPage}} project{id} team{id} assignee{id} state{name}}}`,
    { id: state.id },
    token,
    request,
  );
  if (
    !matchesRun(issue, state.id, state.issue) ||
    blocked(issue) ||
    issue.state.name !== "In Progress"
  )
    throw Error("Review issue changed");
  const send = async (comment, retry) => {
    let result;
    if (retry) {
      const data = await linear(
        `query ReviewReceipt($id:String!){comment(id:$id){id body issue{id} parent{id}}}`,
        { id: comment.id },
        token,
        request,
      );
      result = data.comment;
    } else {
      const data = await linear(
        `mutation ReviewReply($input:CommentCreateInput!){commentCreate(input:$input){success comment{id body issue{id} parent{id}}}}`,
        { input: { ...comment, issueId: state.id } },
        token,
        request,
      );
      if (data.commentCreate?.success) result = data.commentCreate.comment;
    }
    if (
      result?.id !== comment.id ||
      result.issue.id !== state.id ||
      result.body !== comment.body ||
      result.parent?.id !== comment.parentId
    )
      throw Error("Uncertain Linear receipt. Reconcile before continuing.");
    return result.id;
  };
  return Object.assign(send, { description: issue.description });
}

export async function reviewComment(state, comment, retry, request, token) {
  return (await prepareComment(state, request, token))(comment, retry);
}
