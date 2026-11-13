defmodule ScopedAccess do
  @moduledoc "Operator-owned, single-session local access experiment; not a credential broker."
  use GenServer

  @keys ~w(id run resource operation reason expires_at scope evidence)a

  def start_link(run, root), do: GenServer.start_link(__MODULE__, {run, root})
  def request(pid, request), do: GenServer.call(pid, {:request, request})
  def review(pid, id), do: GenServer.call(pid, {:review, id})
  def decide(pid, request, verdict), do: GenServer.call(pid, {:decide, request, verdict})
  def execute(pid, request), do: GenServer.call(pid, {:execute, request})

  @impl true
  def init({run, root}) do
    # A fresh private root is also the restart fence: never reuse a prior session.
    with true <- is_binary(run) and byte_size(run) in 1..128,
         :ok <- File.mkdir(root),
         :ok <- File.chmod(root, 0o700) do
      {:ok, %{run: run, root: root, requests: %{}}}
    else
      _ -> {:stop, :invalid_or_existing_session}
    end
  end

  @impl true
  def handle_call({:request, r}, _from, s) do
    cond do
      not valid?(r, s) ->
        reject(s, :invalid_request)

      Map.has_key?(s.requests, r.id) ->
        reject(s, :replayed)

      true ->
        s = put_in(s.requests[r.id], %{request: r, verdict: :pending})
        record!(s, r, :pending)
        {:reply, :ok, s}
    end
  end

  def handle_call({:review, id}, _from, s) do
    case Map.fetch(s.requests, id) do
      {:ok, entry} -> {:reply, {:ok, entry}, s}
      :error -> reject(s, :unknown_request)
    end
  end

  def handle_call({:decide, r, verdict}, _from, s) do
    if verdict in [:approve, :deny] do
      transition(r, s, fn entry ->
        if entry.verdict == :pending do
          record!(s, r, verdict)
          {:reply, :ok, put_in(s.requests[r.id].verdict, verdict)}
        else
          reject(s, :already_decided)
        end
      end)
    else
      reject(s, :invalid_decision)
    end
  end

  def handle_call({:execute, r}, _from, s) do
    transition(r, s, fn entry ->
      if entry.verdict == :approve do
        # Consume before touching the target. Errors require manual reconciliation.
        record!(s, r, :consumed)
        s = put_in(s.requests[r.id].verdict, :consumed)

        result =
          File.write(Path.join(s.root, "receipt"), "approved local operation\n", [:exclusive])

        outcome = if result == :ok, do: :completed, else: :uncertain
        record!(s, r, outcome)
        {:reply, if(result == :ok, do: :ok, else: {:error, :reconcile}), s}
      else
        reject(s, :not_approved)
      end
    end)
  end

  defp transition(r, s, fun) do
    id = if is_map(r), do: Map.get(r, :id)

    case Map.fetch(s.requests, id) do
      {:ok, entry} ->
        if entry.request == r and valid?(r, s) do
          fun.(entry)
        else
          record!(s, entry.request, :invalidated)
          reject(put_in(s.requests[id].verdict, :invalidated), :stale_or_changed)
        end

      :error ->
        reject(s, :unknown_request)
    end
  end

  defp valid?(r, s) when is_map(r) do
    Enum.sort(Map.keys(r)) == Enum.sort(@keys) and
      Enum.all?(
        [r.id, r.run, r.reason, r.evidence],
        &(is_binary(&1) and byte_size(&1) in 1..4096)
      ) and
      r.run == s.run and r.resource == "receipt" and r.operation == "create" and
      r.scope == %{content: "approved local operation\n", max_uses: 1} and
      is_integer(r.expires_at) and r.expires_at > System.system_time(:second) and
      r.expires_at <= System.system_time(:second) + 300
  end

  defp valid?(_, _), do: false
  defp reject(s, reason), do: {:reply, {:error, reason}, s}

  defp record!(s, r, verdict) do
    # Only a digest binds the exact private inputs; never log worker text or IDs.
    digest = :crypto.hash(:sha256, :erlang.term_to_binary(r)) |> Base.encode16(case: :lower)
    line = JSON.encode!(%{binding: digest, verdict: verdict, at: System.system_time(:second)})
    File.write!(Path.join(s.root, "decisions.jsonl"), line <> "\n", [:append])
    File.chmod!(Path.join(s.root, "decisions.jsonl"), 0o600)
  end
end
