defmodule Liveforge.SessionControlState do
  @moduledoc "Pure, revision-checked session control simulator. Never executes a tool or agent."
  alias Liveforge.SessionBrowser

  def new(session) do
    %{
      session_id: session.id,
      status: session.status,
      attempt: 1,
      revision: 0,
      connected: true,
      writable: true,
      permission: if(session.status == "awaiting", do: request(session, 1), else: nil),
      instructions: [],
      history: [],
      notice: "Simulated harness controls. No external action will execute."
    }
  end

  def fixture("awaiting"), do: new(SessionBrowser.find("sf-143"))
  def fixture("failed"), do: new(SessionBrowser.find("sf-144"))
  def fixture("complete"), do: new(SessionBrowser.find("sf-145"))
  def fixture("cancelled"), do: %{fixture("running") | status: "cancelled"}
  def fixture("disconnected"), do: %{fixture("running") | connected: false}
  def fixture("read_only"), do: %{fixture("running") | writable: false}
  def fixture(_), do: new(SessionBrowser.find("sf-142"))

  def allowed?(nil, _), do: false
  def allowed?(%{connected: false}, _), do: false
  def allowed?(%{writable: false}, _), do: false

  def allowed?(state, action) when action in ~w(cancel instruction),
    do: state.status in ~w(running awaiting)

  def allowed?(state, "retry"), do: state.status in ~w(failed cancelled)

  def allowed?(state, action) when action in ~w(allow deny),
    do:
      state.status == "awaiting" and state.permission != nil and
        state.permission.status == "pending"

  def allowed?(_, _), do: false

  def transition(nil, _), do: {:error, :not_found}

  def transition(state, params) when is_map(params) do
    cond do
      params["session_id"] != state.session_id -> {:error, :wrong_session}
      revision(params["revision"]) != state.revision -> {:error, :stale}
      !state.connected -> {:error, :disconnected}
      !state.writable -> {:error, :read_only}
      !allowed?(state, params["action"]) -> {:error, :unavailable}
      true -> apply_action(state, params["action"], params)
    end
  end

  def transition(_, _), do: {:error, :invalid}

  def error_message(:stale),
    do: "The session changed. Review its current state before trying again."

  def error_message(:read_only), do: "This session is read-only."

  def error_message(:disconnected),
    do: "The simulated harness is disconnected. Actions are unavailable."

  def error_message(:instruction), do: "Enter an instruction between 1 and 500 characters."

  def error_message(:request),
    do: "That permission request is no longer pending. Review the current request."

  def error_message(:wrong_session), do: "This action belongs to a different session."
  def error_message(:not_found), do: "The session no longer exists."
  def error_message(_), do: "This action is not available in the current session state."

  defp apply_action(state, "cancel", _) do
    permission =
      if state.permission && state.permission.status == "pending",
        do: %{state.permission | status: "cancelled"},
        else: state.permission

    commit(
      %{state | status: "cancelled", permission: permission},
      "cancel",
      "Simulated attempt cancelled."
    )
  end

  defp apply_action(state, "retry", _) do
    attempt = state.attempt + 1

    permission =
      if state.permission, do: request(SessionBrowser.find(state.session_id), attempt), else: nil

    commit(
      %{
        state
        | attempt: attempt,
          status: if(permission, do: "awaiting", else: "running"),
          permission: permission
      },
      "retry",
      "Started simulated attempt #{attempt}. Previous fixture output remains historical."
    )
  end

  defp apply_action(state, "instruction", params) do
    text = if is_binary(params["instruction"]), do: String.trim(params["instruction"]), else: ""

    if byte_size(text) <= 4_000 and String.length(text) in 1..500 do
      entry = %{id: state.revision + 1, attempt: state.attempt, text: text}

      commit(
        %{state | instructions: Enum.take(state.instructions ++ [entry], -20)},
        "instruction",
        "Queued instruction: " <> text
      )
    else
      {:error, :instruction}
    end
  end

  defp apply_action(state, action, params) when action in ~w(allow deny) do
    if params["request_id"] == state.permission.id do
      allowed = action == "allow"
      permission = %{state.permission | status: if(allowed, do: "approved", else: "denied")}

      commit(
        %{state | permission: permission, status: if(allowed, do: "running", else: "failed")},
        action,
        if(allowed,
          do: "Allowed this simulated request once. No GitHub call was made.",
          else: "Permission denied. The simulated attempt stopped."
        )
      )
    else
      {:error, :request}
    end
  end

  defp commit(state, action, summary) do
    revision = state.revision + 1
    receipt = %{id: revision, action: action, attempt: state.attempt, summary: summary}

    {:ok,
     %{
       state
       | revision: revision,
         notice: summary,
         history: Enum.take(state.history ++ [receipt], -20)
     }}
  end

  defp request(session, attempt),
    do: %{
      id: "#{session.id}-attempt-#{attempt}-draft-pr",
      status: "pending",
      title: "Create a draft pull request",
      scope: %{
        operation: "github.create_pull_request",
        repository: session.repository,
        branch: session.branch,
        base: "main",
        draft: true
      }
    }

  defp revision(value) when is_integer(value) and value >= 0, do: value

  defp revision(value) when is_binary(value) and byte_size(value) <= 12 do
    case Integer.parse(value) do
      {number, ""} when number >= 0 -> number
      _ -> :invalid
    end
  end

  defp revision(_), do: :invalid
end
