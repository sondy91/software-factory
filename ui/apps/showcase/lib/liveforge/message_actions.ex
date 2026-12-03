defmodule Liveforge.MessageActions do
  @moduledoc "Bounded, allowlisted message data for local message actions."
  @keys ~w(id session_id run_id attempt_id)a

  def normalize(message) when is_map(message) do
    ids = Enum.map(@keys, &Map.get(message, &1))
    time = Map.get(message, :time)
    text = Map.get(message, :text)
    role = Map.get(message, :role)

    with true <- Enum.all?(ids, &valid_id?/1),
         true <- role in ~w(operator agent),
         true <- is_binary(time) and byte_size(time) <= 128 and String.valid?(time),
         {:ok, text} <- bounded_text(text) do
      [id, session_id, run_id, attempt_id] = Enum.map(ids, &:binary.copy/1)

      %{
        id: id,
        session_id: session_id,
        run_id: run_id,
        attempt_id: attempt_id,
        role: :binary.copy(role),
        text: text,
        time: :binary.copy(time)
      }
    else
      _ -> nil
    end
  end

  def normalize(_), do: nil

  defp valid_id?(v),
    do:
      is_binary(v) and byte_size(v) in 1..128 and String.valid?(v) and
        Regex.match?(~r/\A[a-zA-Z0-9_-]+\z/, v)

  defp bounded_text(v) when is_binary(v) do
    prefix = :binary.copy(binary_part(v, 0, min(byte_size(v), 8192)))
    valid_prefix(prefix, if(byte_size(v) > 8192, do: 3, else: 0))
  end

  defp bounded_text(_), do: :error

  defp valid_prefix(v, remaining) do
    cond do
      String.valid?(v) ->
        {:ok, v}

      remaining > 0 and byte_size(v) > 0 ->
        valid_prefix(binary_part(v, 0, byte_size(v) - 1), remaining - 1)

      true ->
        :error
    end
  end

  def fixture(name) when name in ~w(default operator long unavailable empty) do
    {:ok, snapshot} = Liveforge.SessionFeed.snapshot("sf-142")
    role = if name == "operator", do: "operator", else: "agent"
    message = Enum.find(snapshot.events, &(&1.kind == "message" and &1.role == role))

    message =
      if name == "long",
        do: Map.put(message, :text, String.duplicate("A longer message. ", 180)),
        else: message

    %{
      id: "message-actions-#{name}",
      message: if(name == "empty", do: nil, else: message),
      context_token: "fixture-context",
      source_revision: 1,
      unavailable: name == "unavailable"
    }
  end
end
