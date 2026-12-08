defmodule LiveforgeWeb.ClarificationComponents do
  @moduledoc "Accessible, caller-owned clarification questionnaire."
  use Phoenix.Component
  alias Liveforge.Clarifications
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)
  attr(:on_event, :string, default: "questionnaire_event")

  def questionnaire(assigns) do
    state = Clarifications.normalize(assigns.state)
    assigns = assign(assigns, state: state, unavailable: state.readonly or state.disconnected)

    ~H"""
    <section id={@id} class="card petal-scope clarification-card" aria-labelledby={@id <> "-title"}>
      <header><h3 id={@id <> "-title"}>A few questions</h3><p>Share a little context to guide the work.</p></header>
      <p :if={@state.receipt} role="status">{@state.receipt}</p>
      <p :if={@unavailable} class="clarification-muted">Answers cannot be changed while read-only or disconnected.</p>
      <p :if={@state.questions == []} class="clarification-muted">No questions available.</p>
      <form :if={@state.questions != []} phx-change={JS.push(@on_event, value: %{action: "validate"})} phx-submit={JS.push(@on_event, value: %{action: "submit"})} novalidate>
        <input type="hidden" name="questionnaire_id" value={@state.id}/>
        <input type="hidden" name="expected_revision" value={@state.revision}/>
        <div :for={q <- @state.questions} class="clarification-question">
          <% error = Map.get(@state.errors, q.id) %>
          <% input_id = @id <> "-" <> q.id %>
          <fieldset :if={q.type in ["single", "multi"]} disabled={@unavailable or @state.completed} aria-describedby={if error, do: input_id <> "-error"} aria-invalid={if error, do: "true"}>
            <legend>{q.label}<span :if={q.required}> <span aria-hidden="true">*</span><span class="clarification-sr"> (required)</span></span></legend>
            <p :if={q.type == "multi"} class="clarification-hint">Select {q.min} to {q.max}.</p>
            <label :for={option <- q.options} class="clarification-option">
              <input type={if q.type == "single", do: "radio", else: "checkbox"} name={"answers[#{q.id}]" <> if(q.type == "multi", do: "[]", else: "")} value={option.id} checked={if q.type == "multi", do: option.id in Map.get(@state.answers, q.id, []), else: Map.get(@state.answers, q.id) == option.id}/>
              <span>{option.label}</span>
            </label>
          </fieldset>
          <div :if={q.type == "text"}>
            <label for={input_id}>{q.label}<span :if={q.required}> <span aria-hidden="true">*</span><span class="clarification-sr"> (required)</span></span></label>
            <textarea id={input_id} name={"answers[#{q.id}]"} maxlength="1000" disabled={@unavailable or @state.completed} aria-invalid={if error, do: "true"} aria-describedby={if error, do: input_id <> "-error"}>{Map.get(@state.answers, q.id, "")}</textarea>
          </div>
          <p :if={error} id={input_id <> "-error"} class="clarification-error">{error}</p>
        </div>
        <div class="clarification-actions">
          <PetalComponents.Button.button :if={!@state.completed} type="submit" color="primary" size="sm" disabled={@unavailable}>Save answers</PetalComponents.Button.button>
          <PetalComponents.Button.button type="button" color="gray" variant="outline" size="sm" disabled={@unavailable} phx-click={JS.push(@on_event, value: %{action: "reset", questionnaire_id: @state.id, expected_revision: @state.revision})}>Reset answers</PetalComponents.Button.button>
        </div>
      </form>
    </section>
    """
  end
end
