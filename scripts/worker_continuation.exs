defmodule WorkerContinuation do
  @compile {:no_warn_undefined, [{WorkerAccess, :intake!, 2}, {FactoryRun, :supervise!, 4}]}
  @moduledoc "One fresh Codex continuation, with explicit lineage; never resumes a guessed native ID."

  def binding!(root, review, state) do
    if state["harness"] == "grok",
      do: raise("Continuation supports only Codex runs. Retry this Grok run instead.")

    path = Path.join(state["work"], ".factory-outcome.json")
    outcome = JSON.decode!(File.read!(path))
    session = outcome["session_id"]

    unless review["worker_outcome"] == outcome and
             outcome["issue_id"] == state["issue_id"] and
             outcome["outcome"] in ["finished", "blocked"] and is_binary(session) and
             session != "unavailable" and Regex.match?(~r/\A[a-zA-Z0-9_-]{1,128}\z/, session) and
             review["report"]["status"] == "blocked" do
      raise "Continuation requires a stopped selected worker session and blocked report"
    end

    %{
      "run" => review["run"],
      "issue_id" => state["issue_id"],
      "issue" => state["issue_key"],
      "session" => session,
      "request" => review["access_request"],
      "continuation" => "#{review["run"]}:continuation-1",
      "root" => root,
      "workspace" => state["workspace"],
      "work" => state["work"],
      "source" => File.read!(Path.join(root, "run.json")),
      "outcome" => File.read!(path),
      "review" => File.read!(Path.join(root, "operator-review.json"))
    }
  end

  def unchanged?(b),
    do:
      File.lstat(Path.join(b["work"], ".controller-lock")) == {:error, :enoent} and
        unchanged_under_lock?(b)

  def unchanged_under_lock?(b) do
    File.read(Path.join(b["root"], "run.json")) == {:ok, b["source"]} and
      File.read(Path.join(b["work"], ".factory-outcome.json")) == {:ok, b["outcome"]} and
      File.read(Path.join(b["root"], "operator-review.json")) == {:ok, b["review"]} and
      WorkerAccess.intake!(b["workspace"], b["run"]) == b["request"] and
      JSON.decode!(File.read!(Path.join(b["workspace"], ".factory-worker-report.json"))) ==
        JSON.decode!(b["review"])["report"]
  rescue
    _ -> false
  end

  def launch!(b, %{base_sha: sha}) do
    # Exclusive intent precedes process creation. Any missing response is uncertain.
    path = Path.join(b["root"], "continuation.json")
    File.write!(path, JSON.encode!(%{binding: b, result: %{base_sha: sha}}), [:exclusive])
    File.chmod!(path, 0o600)

    prompt = """
    Continue the existing task for #{b["issue"]} in this workspace. This is a new
    continuation session #{b["continuation"]} of stopped worker #{b["session"]}.
    Read .factory-worker-report.json for the blocked task and inspect existing changes.
    The operator approved the fixed run.base_sha read for this task.
    Approved result: #{sha}
    Use this result to continue that task. No other access is approved. Do not commit,
    publish, or change tracker state. Update .factory-worker-report.json when finished.
    Stop if further input is required; there is no automatic retry or further continuation.
    """

    status =
      FactoryRun.supervise!(
        System.find_executable("bash"),
        [
          Path.join(__DIR__, "continue-worker.sh"),
          b["workspace"],
          b["work"],
          b["issue_id"],
          prompt
        ],
        300_000,
        Path.join(b["root"], "continuation-output.jsonl")
      )

    if status != 0, do: raise("Continuation failed; reconcile processes and retained claim")
    :ok
  end
end
