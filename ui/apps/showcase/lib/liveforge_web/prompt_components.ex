defmodule LiveforgeWeb.PromptComponents do
  @moduledoc "Local preview composer and sample reference chips. State and events belong to the host."
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  alias Liveforge.Prompt
  alias PetalComponents.Button

  attr(:id, :string, required: true)
  attr(:state, :map, default: %{})
  attr(:on_change, :string, default: "prompt_change")
  attr(:on_submit, :string, default: "prompt_submit")
  attr(:on_action, :string, default: "prompt_action")

  attr(:context_token, :string, default: nil)
  attr(:source_revision, :integer, default: nil)

  def prompt_input(assigns) do
    assigns = assign(assigns, :state, Prompt.normalize(assigns.state))

    ~H"""
    <section id={@id} class="prompt-demo petal-scope" aria-label="Prompt composer">
      <form id={"#{@id}-form-#{@state.revision}"} class="prompt-composer" phx-change={@on_change} phx-submit={@on_submit}>
        <input :if={@context_token} type="hidden" name="context_token" value={@context_token}/><input :if={!is_nil(@source_revision)} type="hidden" name="source_revision" value={@source_revision}/><label class="prompt-label" for={"#{@id}-text"}>Your prompt</label>
        <textarea id={"#{@id}-text"} name="text" rows="3" maxlength={Prompt.text_limit()} placeholder="Ask anything about your work…" disabled={@state.read_only or !@state.connected} aria-describedby={"#{@id}-help #{@id}-error"}>{@state.text}</textarea>
        <.attachments id={"#{@id}-attachments"} state={@state} on_action={@on_action} context_token={@context_token} source_revision={@source_revision} />
        <div class="prompt-toolbar">
          <div class="prompt-options">
            <label class="prompt-model-label" for={"#{@id}-model"}>Model</label>
            <select id={"#{@id}-model"} name="model" disabled={@state.read_only or !@state.connected}>
              <option :for={{id, label} <- Prompt.models()} value={id} selected={id == @state.model}>{label}</option>
            </select>
            <label class="prompt-web"><input type="hidden" name="web_search" value="false" /><input type="checkbox" name="web_search" value="true" checked={@state.web_search} disabled={@state.read_only or !@state.connected} /> Web search <span>preview</span></label>
          </div>
          <Button.button type="submit" size="sm" disabled={@state.read_only or !@state.connected} aria-label="Submit prompt preview"><span class="hero-arrow-up" aria-hidden="true"></span><span>Send</span></Button.button>
        </div>
      </form>
      <p id={"#{@id}-help"} class="prompt-help">Local preview only · up to 2,000 characters · no files or web requests</p>
      <p id={"#{@id}-error"} class="prompt-error" role="status">{@state.error}</p>
      <div :if={@state.receipts != []} class="prompt-receipts" aria-live="polite"><strong>Local receipts</strong><p :for={receipt <- @state.receipts}>{receipt.text} <span>· {receipt.model} · {length(receipt.attachments)} sample references{if receipt.web_search, do: " · web preview on"}</span></p></div>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:state, :map, default: %{})
  attr(:on_action, :string, default: "prompt_action")

  attr(:context_token, :string, default: nil)
  attr(:source_revision, :integer, default: nil)

  def attachments(assigns) do
    assigns = assign(assigns, :state, Prompt.normalize(assigns.state))

    ~H"""
    <div id={@id} class="prompt-attachments" aria-label="Sample context">
      <div :if={@state.attachments != []} class="prompt-chips" aria-label="Selected sample context">
        <div :for={{id, label, kind} <- Enum.filter(Prompt.samples(), fn {id, _, _} -> id in @state.attachments end)} class="prompt-chip">
          <span><strong>{label}</strong><small>{kind}</small></span>
          <button type="button" aria-label={"Remove #{label}"} disabled={@state.read_only or !@state.connected} phx-click={JS.push(@on_action, value: %{action: "remove", id: id, context_token: @context_token, source_revision: if(is_nil(@source_revision), do: nil, else: Integer.to_string(@source_revision))})}>×</button>
        </div>
      </div>
      <details :if={length(@state.attachments) < length(Prompt.samples())} class="prompt-add">
        <summary>Add sample context</summary>
        <div class="prompt-samples">
          <button :for={{id, label, kind} <- Enum.reject(Prompt.samples(), fn {id, _, _} -> id in @state.attachments end)} type="button" disabled={@state.read_only or !@state.connected} phx-click={JS.push(@on_action, value: %{action: "add", id: id, context_token: @context_token, source_revision: if(is_nil(@source_revision), do: nil, else: Integer.to_string(@source_revision))})}>{label} <span>· {kind}</span></button>
        </div>
      </details>
      <p :if={@state.attachments == []} class="prompt-attachment-hint">Choose a sample reference; no file upload.</p>
    </div>
    """
  end
end
