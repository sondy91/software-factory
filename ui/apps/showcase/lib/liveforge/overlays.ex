defmodule Liveforge.Overlays do
  @moduledoc "Local, bounded state for the fixed overlay demonstration."
  @max_revision 2_147_483_647

  def attributes("overlay_primitives", variant) do
    %{state: normalize(%{readonly: variant == "readonly", empty: variant == "empty"})}
  end

  def attributes(_, _), do: %{}

  def normalize(input) when is_map(input) do
    revision = get(input, :revision)

    %{
      session_id: "sf-142",
      context_token: token(get(input, :context_token)),
      revision:
        if(is_integer(revision) and revision >= 0 and revision <= @max_revision,
          do: revision,
          else: 0
        ),
      pinned: get(input, :pinned) == true,
      preference: get(input, :preference) == true,
      readonly: get(input, :readonly) == true,
      disconnected: get(input, :disconnected) == true,
      empty: get(input, :empty) == true,
      receipt: receipt(get(input, :receipt))
    }
  end

  def normalize(_), do: normalize(%{})

  def event(state, params) do
    s = normalize(state)

    if s.readonly or s.disconnected or s.empty or s.revision == @max_revision or
         not is_map(params) or params["session_id"] != s.session_id or
         params["expected_revision"] != Integer.to_string(s.revision) or
         (s.context_token != nil and params["context_token"] != s.context_token) do
      s
    else
      transition(s, params)
    end
  end

  defp transition(s, %{"action" => "pin"}) do
    pinned = not s.pinned

    %{
      s
      | pinned: pinned,
        revision: s.revision + 1,
        receipt: if(pinned, do: "Session pinned locally.", else: "Session unpinned locally.")
    }
  end

  defp transition(s, %{"action" => "preference", "preference" => value})
       when value in ["on", "off"] do
    %{
      s
      | preference: value == "on",
        revision: s.revision + 1,
        receipt: "Preference saved locally."
    }
  end

  defp transition(s, _), do: s

  defp receipt(value)
       when value in [
              "Session pinned locally.",
              "Session unpinned locally.",
              "Preference saved locally."
            ],
       do: value

  defp receipt(_), do: nil

  defp token(value) when is_binary(value) and byte_size(value) in 1..80 do
    if String.valid?(value) and Regex.match?(~r/\A[a-zA-Z0-9_-]+\z/, value),
      do: :binary.copy(value),
      else: nil
  end

  defp token(_), do: nil
  defp get(m, k), do: Map.get(m, k, Map.get(m, Atom.to_string(k)))
end
