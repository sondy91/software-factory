defmodule IssueReadBroker do
  @moduledoc """
  One fixed-scope, brokered read of an assigned issue, plus one bounded
  continuation to a reviewed draft PR.

  The worker never holds a Linear credential. It submits a typed request;
  only the owning (operator/controller) process may review, decide, execute,
  or continue. The broker holds the upstream `fetcher` and the `deliver`
  callback, consumes an approval before any external read, and releases only
  an allowlist projection of the upstream record. A continuation is accepted
  only when delivery reports a draft PR that passed independent review.
  No shell, arbitrary path, write operation, or merge is offered.
  """

  use GenServer

  @request_id ~r/\Areq-[A-Za-z0-9_-]{4,64}\z/
  @uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  @identifier ~r/\AAS-\d+\z/
  @states ["Backlog", "Todo", "In Progress", "In Review", "Done", "Canceled", "Duplicate"]
  @sensitive ~r/(?:lin_api_|gh[pousr]_|github_pat_|sk-[A-Za-z0-9]|bearer\s+|-----BEGIN |[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})/i
  @request_keys ~w(evidence expires_at id issue_id operation reason run target)

  # Worker-facing: submit the one request this session will ever hold.
  def request(pid, request), do: GenServer.call(pid, {:request, request})

  # Operator-only from here on.
  def review(pid, id), do: GenServer.call(pid, {:review, id})
  def decide(pid, request, verdict), do: GenServer.call(pid, {:decide, request, verdict})
  def execute(pid, request), do: GenServer.call(pid, {:execute, request})
  def continue(pid, request), do: GenServer.call(pid, {:continue, request})

  def start_link(root, policy) when is_map(policy) do
    GenServer.start_link(__MODULE__, {root, policy, self()})
  end

  @impl true
  def init({root, policy, owner}) do
    if is_binary(root) and File.exists?(root) do
      {:stop, :reconcile}
    else
      init_fresh(root, policy, owner)
    end
  end

  defp init_fresh(root, policy, owner) do
    with true <- is_binary(root) and root != "",
         true <- valid_policy?(policy),
         :ok <- File.mkdir(root),
         :ok <- File.chmod(root, 0o700) do
      journal = Path.join(root, "broker-session.jsonl")

      case File.open(journal, [:write, :exclusive]) do
        {:ok, file} ->
          File.chmod!(journal, 0o600)
          File.close(file)

          {:ok,
           %{
             root: root,
             journal: journal,
             owner: owner,
             policy: policy,
             request: nil,
             status: :idle,
             filtered: nil,
             delivery: nil
           }}

        _ ->
          {:stop, :reconcile}
      end
    else
      _ -> {:stop, :invalid_policy_or_existing_session}
    end
  end

  @impl true
  def handle_call({:request, request}, _from, s) do
    cond do
      not valid_request?(request, s.policy) ->
        {:reply, {:error, :invalid_request}, s}

      s.request != nil and s.request["id"] == request["id"] ->
        {:reply, {:error, :replayed}, s}

      s.request != nil ->
        {:reply, {:error, :session_bound}, s}

      true ->
        record!(s, request, :pending)
        {:reply, :ok, %{s | request: request, status: :pending}}
    end
  end

  def handle_call({action, id}, {caller, _}, s) when action in [:review] do
    if caller != s.owner do
      {:reply, {:error, :not_operator}, s}
    else
      if is_map(s.request) and Map.get(s.request, "id") == id do
        {:reply, {:ok, %{request: s.request, verdict: s.status}}, s}
      else
        {:reply, {:error, :unknown_request}, s}
      end
    end
  end

  def handle_call({action, request, value}, {caller, _}, s)
      when action in [:decide] do
    if caller != s.owner do
      {:reply, {:error, :not_operator}, s}
    else
      handle_decide(request, value, s)
    end
  end

  def handle_call({action, request}, {caller, _}, s) when action in [:execute, :continue] do
    if caller != s.owner do
      {:reply, {:error, :not_operator}, s}
    else
      case action do
        :execute -> handle_execute(request, s)
        :continue -> handle_continuation(request, s)
      end
    end
  end

  defp handle_decide(request, verdict, s) do
    cond do
      verdict not in [:approve, :deny] ->
        {:reply, {:error, :invalid_decision}, s}

      not exact?(request, s) ->
        {:reply, {:error, :stale_or_changed}, invalidate(s)}

      s.status != :pending ->
        {:reply, {:error, :already_decided}, s}

      true ->
        {:reply, :ok, record!(s, request, verdict)}
    end
  end

  defp handle_execute(request, s) do
    cond do
      not exact?(request, s) ->
        {:reply, {:error, :stale_or_changed}, invalidate(s)}

      s.status != :approve ->
        {:reply, {:error, :not_approved}, s}

      true ->
        # Consume before any external call: a crash or missing response is
        # uncertain and must be reconciled, never retried silently.
        s = record!(s, request, :consumed)

        case fetch(s) do
          {:ok, filtered} ->
            {:reply, {:ok, filtered}, record!(%{s | filtered: filtered}, request, :completed)}

          {:error, :not_assigned} ->
            {:reply, {:error, :not_assigned}, record!(s, request, :rejected_unassigned)}

          {:error, :not_found} ->
            {:reply, {:error, :not_found}, record!(s, request, :not_found)}

          _ ->
            {:reply, {:error, :reconcile}, record!(s, request, :uncertain)}
        end
    end
  end

  defp handle_continuation(request, s) do
    cond do
      not exact?(request, s) ->
        {:reply, {:error, :stale_or_changed}, invalidate(s)}

      s.status == :continued ->
        {:reply, {:error, :already_continued}, s}

      s.status != :completed ->
        {:reply, {:error, :not_completed}, s}

      true ->
        s = record!(s, request, :delivering)

        case deliver(s) do
          {:ok, delivery} ->
            {:reply, {:ok, delivery}, record!(%{s | delivery: delivery}, request, :continued)}

          {:error, :rejected} ->
            {:reply, {:error, :delivery_rejected}, record!(s, request, :delivery_rejected)}

          _ ->
            {:reply, {:error, :reconcile}, record!(s, request, :uncertain)}
        end
    end
  end

  defp fetch(s) do
    raw =
      try do
        s.policy.fetcher.(s.policy.issue_id)
      rescue
        _ -> {:error, :uncertain}
      catch
        _, _ -> {:error, :uncertain}
      end

    case raw do
      {:ok, upstream} when is_map(upstream) -> project(upstream, s.policy)
      {:error, :not_found} -> {:error, :not_found}
      _ -> {:error, :uncertain}
    end
  end

  defp deliver(s) do
    result =
      try do
        s.policy.deliver.(s.filtered)
      rescue
        _ -> {:error, :uncertain}
      catch
        _, _ -> {:error, :uncertain}
      end

    case result do
      {:ok, delivery} when is_map(delivery) ->
        if valid_delivery?(delivery), do: {:ok, delivery}, else: {:error, :rejected}

      {:error, _} = error ->
        error

      _ ->
        {:error, :uncertain}
    end
  end

  # Allowlist projection only. Anything the upstream record carried beyond
  # these five fields is dropped before the worker can see it.
  @doc false
  def project(upstream, policy) when is_map(upstream) do
    if upstream["assignee_id"] != policy.owner_id do
      {:error, :not_assigned}
    else
      project_assigned(upstream, policy)
    end
  end

  def project(_, _), do: {:error, :uncertain}

  defp project_assigned(upstream, policy) do
    with true <- upstream["id"] == policy.issue_id,
         {:ok, identifier} <- bounded(upstream["identifier"], @identifier, 32),
         {:ok, title} <- bounded(upstream["title"], nil, 200),
         {:ok, state} <- bounded(upstream["state"], nil, 64),
         true <- state in @states,
         {:ok, url} <- bounded(upstream["url"], ~r/\Ahttps:\/\/linear\.app\//, 512),
         true <- is_binary(upstream["assignee_id"]) do
      {:ok,
       %{
         "identifier" => identifier,
         "title" => title,
         "state" => state,
         "assignee_id" => upstream["assignee_id"],
         "url" => url
       }}
    else
      _ -> {:error, :uncertain}
    end
  end

  defp bounded(value, pattern, max) when is_binary(value) do
    if byte_size(value) in 1..max and not Regex.match?(~r/[\x00-\x1f\x7f]/, value) and
         (pattern == nil or Regex.match?(pattern, value)) do
      {:ok, value}
    else
      :error
    end
  end

  defp bounded(_, _, _), do: :error

  defp valid_delivery?(delivery) do
    delivery["draft"] == true and delivery["review"] == "passed" and
      is_binary(delivery["pr_url"]) and
      Regex.match?(~r/\Ahttps:\/\/github\.com\/[^\/]+\/[^\/]+\/pull\/\d+\z/, delivery["pr_url"])
  end

  defp valid_request?(request, policy) when is_map(request) do
    Enum.sort(Map.keys(request)) == Enum.sort(@request_keys) and
      is_binary(request["id"]) and Regex.match?(@request_id, request["id"]) and
      request["run"] == policy.run and request["issue_id"] == policy.issue_id and
      request["operation"] == "read" and request["target"] == "issue" and
      Enum.all?(~w(reason evidence), fn key ->
        value = request[key]

        is_binary(value) and byte_size(value) in 1..4096 and
          not Regex.match?(@sensitive, value) and not Regex.match?(~r/[\x00-\x1f\x7f]/, value)
      end) and
      is_integer(request["expires_at"]) and
      request["expires_at"] > System.system_time(:second) and
      request["expires_at"] <= System.system_time(:second) + 300
  end

  defp valid_request?(_, _), do: false

  defp valid_policy?(policy) do
    is_binary(policy.run) and byte_size(policy.run) in 1..128 and
      is_binary(policy.issue_id) and Regex.match?(@uuid, policy.issue_id) and
      is_binary(policy.owner_id) and Regex.match?(@uuid, policy.owner_id) and
      is_function(policy.fetcher, 1) and is_function(policy.deliver, 1)
  end

  defp exact?(request, s) do
    is_map(s.request) and request == s.request and valid_request?(request, s.policy)
  end

  defp invalidate(s) do
    if s.request, do: record!(s, s.request, :invalidated), else: s
  end

  defp record!(s, request, status) do
    # Digests only: no worker text, upstream data, or credentials in the journal.
    digest =
      :crypto.hash(:sha256, :erlang.term_to_binary(request)) |> Base.encode16(case: :lower)

    File.write!(s.journal, JSON.encode!(%{binding: digest, status: status}) <> "\n", [:append])
    %{s | status: status}
  end

  # Host fetcher: the only place a Linear credential is read. It runs in the
  # broker process, selects only the projected fields upstream, and returns
  # a normalized raw record; the token is never returned or logged. Tests
  # inject a fake fetcher instead and never touch the network.
  def linear_fetcher do
    fn issue_id ->
      token = System.get_env("LINEAR_API_KEY")

      if token in [nil, ""] do
        {:error, :uncertain}
      else
        case httpc_issue(token, issue_id) do
          {:ok, decoded} -> normalize_linear(decoded)
          _ -> {:error, :uncertain}
        end
      end
    end
  end

  @doc false
  def normalize_linear(%{"data" => %{"issue" => issue}}) when is_map(issue) do
    assignee = issue["assignee"]
    state = issue["state"]

    raw = %{
      "id" => issue["id"],
      "identifier" => issue["identifier"],
      "title" => issue["title"],
      "state" => if(is_map(state), do: state["name"], else: nil),
      "assignee_id" => if(is_map(assignee), do: assignee["id"], else: nil),
      "url" => issue["url"]
    }

    {:ok, raw}
  end

  def normalize_linear(_), do: {:error, :uncertain}

  defp httpc_issue(token, issue_id) do
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)

    query =
      "query($id: ID!) { issue(id: $id) { id identifier title url assignee { id } state { name } } }"

    body = JSON.encode!(%{"query" => query, "variables" => %{"id" => issue_id}})

    case :httpc.request(
           :post,
           {~c"https://api.linear.app/graphql",
            [
              {~c"content-type", ~c"application/json"},
              {~c"authorization", String.to_charlist(token)}
            ], ~c"application/json", String.to_charlist(body)},
           [{:timeout, 10_000}],
           []
         ) do
      {:ok, {{_, 200, _}, _headers, response}} -> JSON.decode(response)
      _ -> :error
    end
  end
end
