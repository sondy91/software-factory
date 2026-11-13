unless Code.ensure_loaded?(WorkerContinuation),
  do: Code.require_file("worker_continuation.exs", __DIR__)

defmodule WorkerAccess do
  @moduledoc "Fixed-policy handoff read; operator identity is the owning BEAM process."
  use GenServer

  @sensitive ~r/(?:lin_api_|gh[pousr]_|github_pat_|sk-[A-Za-z0-9]|bearer\s+|-----BEGIN |[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})/i

  def intake!(workspace, run) do
    path = Path.join(workspace, ".factory-worker-access.json")

    case File.lstat(path) do
      {:error, :enoent} ->
        nil

      {:ok, %{type: :regular, size: n}} when n in 1..16_384 ->
        bytes = File.read!(path)

        r =
          case JSON.decode(bytes) do
            {:ok, decoded} when byte_size(bytes) <= 16_384 -> decoded
            _ -> raise "Invalid worker access request JSON"
          end

        unless valid_shape?(r, run) and r["expires_at"] <= System.system_time(:second) + 300,
          do: raise("Invalid or sensitive-looking worker access request")

        r

      _ ->
        raise "Unsafe worker access request"
    end
  end

  def valid?(r, run) when is_map(r) do
    valid_shape?(r, run) and r["expires_at"] > System.system_time(:second) and
      r["expires_at"] <= System.system_time(:second) + 300
  end

  def valid?(_, _), do: false

  defp valid_shape?(r, run) when is_map(r) do
    Enum.sort(Map.keys(r)) == ~w(evidence expires_at id operation reason run target) and
      Enum.all?(~w(id evidence reason), fn key ->
        value = r[key]

        is_binary(value) and byte_size(value) in 1..4096 and
          not Regex.match?(@sensitive, value) and not Regex.match?(~r/[\x00-\x1f\x7f]/, value)
      end) and
      r["run"] == run and r["operation"] == "read" and r["target"] == "run.base_sha" and
      is_integer(r["expires_at"]) and r["expires_at"] > 0
  end

  defp valid_shape?(_, _), do: false

  def start_link(root, request),
    do: GenServer.start_link(__MODULE__, {root, request, self()})

  def start_link(root, request, binding),
    do: GenServer.start_link(__MODULE__, {root, request, self(), binding})

  def continue(pid, request, binding),
    do: GenServer.call(pid, {:continue, request, binding}, 310_000)

  def decide(pid, request, verdict), do: GenServer.call(pid, {:decide, request, verdict})
  def execute(pid, request), do: GenServer.call(pid, {:execute, request})

  @impl true
  def init({root, r, owner}), do: init({root, r, owner, nil})

  def init({root, r, owner, binding}) do
    run = :crypto.hash(:sha256, Path.expand(root)) |> Base.encode16(case: :lower)
    journal = Path.join(root, "access-session.jsonl")

    if valid?(r, run) do
      case File.open(journal, [:write, :exclusive]) do
        {:ok, file} ->
          File.chmod!(journal, 0o600)
          IO.binwrite(file, JSON.encode!(%{request: r, status: "pending"}) <> "\n")
          File.close(file)

          {:ok,
           %{
             binding: binding,
             root: root,
             r: r,
             owner: owner,
             status: :pending,
             journal: journal,
             source: File.read!(Path.join(root, "run.json")),
             run: run
           }}

        _ ->
          {:stop, :reconcile}
      end
    else
      {:stop, :invalid_request}
    end
  end

  @impl true
  def handle_call(_, {caller, _}, s) when caller != s.owner,
    do: {:reply, {:error, :not_operator}, s}

  def handle_call({action, r, value}, from, s) when action == :decide do
    handle_action({:decide, value}, r, from, s)
  end

  def handle_call({:continue, r, binding}, from, s) do
    if is_map(s.binding) and binding == s.binding and WorkerContinuation.unchanged?(binding) do
      case handle_action(:execute, r, from, s) do
        {:reply, {:ok, result}, s} ->
          s = record!(s, :delivering)

          try do
            :ok = WorkerContinuation.launch!(binding, result)
            {:reply, :ok, record!(s, :continued)}
          rescue
            _ -> {:reply, {:error, :reconcile}, record!(s, :uncertain)}
          end

        other ->
          other
      end
    else
      {:reply, {:error, :stale_or_changed}, record!(s, :invalidated)}
    end
  end

  def handle_call({:execute, r}, from, s), do: handle_action(:execute, r, from, s)

  defp handle_action(action, r, _from, s) do
    cond do
      r != s.r or not valid?(r, s.run) ->
        s = record!(s, :invalidated)
        {:reply, {:error, :stale_or_changed}, s}

      action in [{:decide, :approve}, {:decide, :deny}] and s.status == :pending ->
        {:decide, verdict} = action
        {:reply, :ok, record!(s, verdict)}

      action == :execute and s.status == :approve ->
        # Fence retries before reading. A crash or missing response requires reconciliation.
        s = record!(s, :consumed)

        result =
          with {:ok, bytes} <- File.read(Path.join(s.root, "run.json")),
               true <- bytes == s.source,
               {:ok, data} <- JSON.decode(bytes),
               sha when is_binary(sha) <- data["base_sha"],
               true <- Regex.match?(~r/\A[0-9a-f]{40}\z/, sha),
               do: {:ok, sha}

        case result do
          {:ok, sha} -> {:reply, {:ok, %{base_sha: sha}}, record!(s, :completed)}
          _ -> {:reply, {:error, :reconcile}, record!(s, :uncertain)}
        end

      true ->
        {:reply, {:error, :not_approved}, s}
    end
  end

  defp record!(s, status) do
    File.write!(s.journal, JSON.encode!(%{status: status}) <> "\n", [:append])
    %{s | status: status}
  end
end
