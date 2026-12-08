defmodule LiveforgeWeb.VerificationComponents do
  @moduledoc "Caller-reported verification checks, without execution or release decisions."
  use Phoenix.Component
  alias Liveforge.Verification

  attr(:id, :string, required: true)
  attr(:data, :map, default: %{})

  def verification_checks(assigns) do
    assigns = assign(assigns, :snapshot, Verification.normalize(assigns.data))

    ~H"""
    <section id={@id} class="verification-panel" aria-label="Verification checks">
      <header class="verification-heading">
        <div><p class="verification-kicker">QUALITY SIGNALS</p><h3>Verification checks</h3><p class="verification-subtitle">Caller-reported results</p></div>
        <span class={["verification-summary", "is-#{@snapshot.status}"]}>{summary(@snapshot.status)}</span>
      </header>
      <p class="verification-note">{explanation(@snapshot.status)} Checks do not authorize a release.</p>
      <p :if={@snapshot.invalid} class="verification-notice">Some check data was invalid, duplicated, or exceeded the display limit.</p>
      <p :if={@snapshot.checks == []} class="verification-empty">No check results supplied.</p>
      <ul :if={@snapshot.checks != []} class="verification-list">
        <li :for={check <- @snapshot.checks} class="verification-item">
          <span class={["verification-dot", "is-#{check.status}"]} aria-hidden="true"></span>
          <div class="verification-content"><div class="verification-title"><strong>{check.name}</strong><span class="verification-kind">{kind(check.kind)}</span><span class="verification-requirement">{if check.id in @snapshot.required_ids, do: "Required", else: "Advisory"}</span></div>
            <p :if={check.timing != ""} class="verification-time">{check.timing}</p>
            <details :if={check.details != ""}><summary>Details</summary><p>{check.details}</p></details>
          </div>
          <span class={["verification-status", "is-#{check.status}"]}>{status(check.status)}</span>
        </li>
      </ul>
      <div :if={@snapshot.missing != []} class="verification-missing"><strong>Required results missing</strong><ul><li :for={id <- @snapshot.missing}>{id}</li></ul></div>
    </section>
    """
  end

  defp summary(:blocked), do: "Blocked"
  defp summary(:checking), do: "Checking"
  defp summary(:passed), do: "Checks passed"
  defp summary(_), do: "Incomplete"
  defp explanation(:blocked), do: "A required check failed."
  defp explanation(:checking), do: "Required checks are in progress or pending."
  defp explanation(:passed), do: "All supplied required checks passed."
  defp explanation(_), do: "Required results are missing or unavailable."
  defp status(:passed), do: "Passed"
  defp status(:failed), do: "Failed"
  defp status(:running), do: "Running"
  defp status(:pending), do: "Pending"
  defp status(:skipped), do: "Skipped"
  defp status(_), do: "Unknown"
  defp kind(:format), do: "Format"
  defp kind(:test), do: "Test"
  defp kind(:build), do: "Build"
  defp kind(:security), do: "Security"
  defp kind(:review), do: "Review"
  defp kind(_), do: "Other"
end
