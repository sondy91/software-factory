defmodule Liveforge.SessionFeedAdapter do
  @moduledoc "Read-only source of a single, coherent session snapshot."
  @callback snapshot(String.t()) :: {:ok, map()} | {:error, :not_found | :invalid_snapshot}
end
