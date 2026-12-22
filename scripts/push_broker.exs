defmodule PushBroker do
  @moduledoc """
  Host-side broker for worker push requests.

  The worker never holds a GitHub credential. It sends a typed request
  over a per-run Unix socket; the broker validates the run binding,
  branch, base, and expiry, then performs the push (and optionally a
  draft PR) using host credentials. Responses contain typed results
  only: branch, sha, and PR URL. No secrets leave the broker.
  """

  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @sha ~r/\A[0-9a-f]{40}\z/
  @request_id ~r/\Areq-[A-Za-z0-9_-]{4,64}\z/

  @doc """
  Validate a request against the run policy. Returns :ok or
  {:error, reason}. Pure; performs no I/O.
  """
  def validate(request, policy) do
    with {:ok, _} <- check(request["operation"] in ["push", "open_draft_pr"], "unknown operation"),
         {:ok, _} <-
           check(
             is_binary(request["request_id"]) and Regex.match?(@request_id, request["request_id"]),
             "invalid request_id"
           ),
         {:ok, _} <- check(request["run_id"] == policy.run_id, "run_id mismatch"),
         {:ok, _} <-
           check(
             is_binary(request["issue_id"]) and Regex.match?(@uuid, request["issue_id"]),
             "invalid issue_id"
           ),
         {:ok, _} <- check(request["issue_id"] == policy.issue_id, "issue_id mismatch"),
         {:ok, _} <- check(request["repo"] == policy.repo, "repo mismatch"),
         {:ok, _} <- check(request["base"] == policy.base, "base mismatch"),
         {:ok, _} <-
           check(is_binary(request["sha"]) and Regex.match?(@sha, request["sha"]), "invalid sha"),
         {:ok, _} <-
           check(request["branch"] == "factory-eval/#{request["issue_id"]}", "branch not allowed"),
         {:ok, _} <- check(request["branch"] != policy.base, "cannot push to base branch"),
         {:ok, _} <-
           check(
             is_integer(request["expires_at"]) and
               request["expires_at"] > System.system_time(:second),
             "expired"
           ) do
      :ok
    end
  end

  defp check(true, _reason), do: {:ok, :ok}
  defp check(false, reason), do: {:error, reason}

  @doc """
  Handle one request. `seen` is the set of completed request_ids for
  replay protection. `runner` receives {:push, request} or
  {:open_draft_pr, request} and returns {:ok, map} or {:error, reason}.
  """
  def handle(request, policy, seen, runner) do
    case validate(request, policy) do
      :ok ->
        if MapSet.member?(seen, request["request_id"]) do
          {:error, "replay", seen}
        else
          case runner.({String.to_atom(request["operation"]), request}) do
            {:ok, result} -> {:ok, result, MapSet.put(seen, request["request_id"])}
            {:error, reason} -> {:error, reason, seen}
          end
        end

      {:error, reason} ->
        {:error, reason, seen}
    end
  end

  @doc "Default host runner: push from the host workspace, then open a draft PR."
  def host_runner(workspace) do
    fn
      {:push, request} ->
        case System.cmd("git", ["-C", workspace, "push", "origin", "HEAD:#{request["branch"]}"],
               stderr_to_stdout: true
             ) do
          {_, 0} -> {:ok, %{"branch" => request["branch"], "sha" => request["sha"]}}
          {output, _} -> {:error, "push failed: #{String.slice(output, 0, 200)}"}
        end

      {:open_draft_pr, request} ->
        case System.cmd(
               "gh",
               [
                 "pr",
                 "create",
                 "--draft",
                 "--base",
                 request["base"],
                 "--head",
                 request["branch"],
                 "--title",
                 request["title"],
                 "--body",
                 request["body"]
               ],
               stderr_to_stdout: true
             ) do
          {url, 0} ->
            {:ok,
             %{
               "branch" => request["branch"],
               "sha" => request["sha"],
               "pr_url" => String.trim(url)
             }}

          {output, _} ->
            {:error, "pr create failed: #{String.slice(output, 0, 200)}"}
        end
    end
  end

  @doc "Serve one run over a Unix socket. Blocks until the socket is removed."
  def serve!(socket_path, policy, runner) do
    File.rm(socket_path)

    {:ok, listen} =
      :gen_tcp.listen(0,
        mode: :binary,
        packet: :line,
        active: false,
        reuse_address: true,
        ip: {:local, String.to_charlist(socket_path)}
      )

    seen = MapSet.new()

    loop = fn loop, seen ->
      case :gen_tcp.accept(listen) do
        {:ok, socket} ->
          result =
            case :gen_tcp.recv(socket, 0, 10_000) do
              {:ok, line} ->
                handle(JSON.decode!(line), policy, seen, runner)

              _ ->
                {:error, "unreadable request", seen}
            end

          response =
            case result do
              {:ok, payload, new_seen} ->
                {JSON.encode!(%{"status" => "ok", "result" => payload}), new_seen}

              {:error, reason, unchanged} ->
                {JSON.encode!(%{"status" => "error", "error" => reason}), unchanged}
            end

          :gen_tcp.send(socket, elem(response, 0) <> "\n")
          :gen_tcp.close(socket)
          loop.(loop, elem(response, 1))

        {:error, _reason} ->
          seen
      end
    end

    loop.(loop, seen)
  end
end

if System.get_env("PUSH_BROKER_TEST") != "1" do
  {options, _rest, invalid} =
    OptionParser.parse(System.argv(),
      strict: [
        socket: :string,
        repo: :string,
        run_id: :string,
        issue_id: :string,
        base: :string,
        workspace: :string
      ]
    )

  if invalid != [] or is_nil(options[:socket]) or is_nil(options[:repo]) or
       is_nil(options[:run_id]) or
       is_nil(options[:issue_id]) or is_nil(options[:base]) or is_nil(options[:workspace]) do
    IO.puts(
      :stderr,
      "Usage: elixir scripts/push_broker.exs --socket PATH --repo owner/repo --run-id ID --issue-id UUID --base main --workspace PATH"
    )

    System.halt(2)
  end

  policy = %{
    socket: options[:socket],
    repo: options[:repo],
    run_id: options[:run_id],
    issue_id: options[:issue_id],
    base: options[:base]
  }

  File.chmod!(Path.dirname(options[:socket]), 0o700, fn _path, _mode -> :ok end)
  PushBroker.serve!(options[:socket], policy, PushBroker.host_runner(options[:workspace]))
end
