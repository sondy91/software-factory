defmodule LiveforgeUI.FormPrimitives do
  @moduledoc "Native form extensions. The caller owns validation, changesets, tags and upload storage."
  use Phoenix.Component
  alias LiveforgeUI.InputComponents
  alias Phoenix.LiveView.JS

  attr(:field, Phoenix.HTML.FormField, required: true)
  attr(:label, :string, required: true)
  attr(:kind, :string, default: "input", values: ~w(input textarea select checkbox switch radio))
  attr(:type, :string, default: "text")
  attr(:options, :list, default: [])
  attr(:help, :string, default: nil)

  attr(:show_errors, :boolean,
    default: false,
    doc: "Show even before used_input? (e.g. after submit)."
  )

  attr(:translate_error, :any, default: &__MODULE__.translate_error/1)

  attr(:rest, :global,
    include:
      ~w(placeholder required disabled readonly autocomplete min max step maxlength minlength rows form)
  )

  def form_control(assigns) do
    field = assigns.field

    errors =
      if assigns.show_errors or Phoenix.Component.used_input?(field),
        do: Enum.map(field.errors, assigns.translate_error),
        else: []

    assigns =
      assign(assigns,
        control_id: field.id,
        control_name: field.name,
        value:
          if(assigns.kind == "input" and assigns.type == "password", do: nil, else: field.value),
        error: if(errors == [], do: nil, else: Enum.join(errors, ". ")),
        checked: Phoenix.HTML.Form.normalize_value("checkbox", field.value)
      )

    ~H"""
    <InputComponents.input_field :if={@kind == "input"} id={@control_id} name={@control_name} label={@label} type={@type} value={@value} help={@help} error={@error} {@rest}/>
    <InputComponents.textarea_field :if={@kind == "textarea"} id={@control_id} name={@control_name} label={@label} value={@value} help={@help} error={@error} {@rest}/>
    <InputComponents.select_field :if={@kind == "select"} id={@control_id} name={@control_name} label={@label} value={@value} options={@options} help={@help} error={@error} {@rest}/>
    <InputComponents.checkbox_field :if={@kind == "checkbox"} id={@control_id} name={@control_name} label={@label} checked={@checked} help={@help} error={@error} {@rest}/>
    <InputComponents.switch_field :if={@kind == "switch"} id={@control_id} name={@control_name} label={@label} checked={@checked} help={@help} error={@error} {@rest}/>
    <InputComponents.radio_group :if={@kind == "radio"} id={@control_id} name={@control_name} label={@label} value={@value} options={@options} help={@help} error={@error} {@rest}/>
    """
  end

  def translate_error({message, opts}) do
    Enum.reduce(opts, message, fn {key, value}, acc ->
      if String.contains?(acc, "%{#{key}}"),
        do:
          String.replace(
            acc,
            "%{#{key}}",
            if(is_binary(value) or is_atom(value) or is_number(value),
              do: to_string(value),
              else: inspect(value)
            )
          ),
        else: acc
    end)
  end

  attr(:id, :string, required: true)

  attr(:errors, :list,
    required: true,
    doc: "List of %{id: control_id, message: translated_text}."
  )

  attr(:title, :string, default: "Review these fields")

  def error_summary(assigns) do
    ~H"""
    <section :if={@errors != []} id={@id} class="foundation-error-summary" role="alert" tabindex="-1" aria-labelledby={@id <> "-title"}><h3 id={@id <> "-title"}>{@title}</h3><ul><li :for={error <- @errors}><a href={"#" <> error.id} phx-click={JS.focus(to: "#" <> error.id)}>{error.message}</a></li></ul></section>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:value, :any, default: "")
  attr(:min, :any, default: nil)
  attr(:max, :any, default: nil)
  attr(:step, :any, default: 1)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:readonly, :boolean, default: false)
  attr(:rest, :global, include: ~w(form required placeholder))

  def number_input(assigns) do
    if Decimal.compare(Decimal.new(to_string(assigns.step)), Decimal.new(0)) != :gt,
      do: raise(ArgumentError, "number input step must be positive")

    if assigns.min != nil and assigns.max != nil and
         Decimal.compare(Decimal.new(to_string(assigns.min)), Decimal.new(to_string(assigns.max))) ==
           :gt,
       do: raise(ArgumentError, "number input requires max >= min")

    ~H"""
    <div id={@id <> "-stepper"} phx-hook="NumberStepper" class="foundation-stepper" data-readonly={to_string(@readonly)}>
      <InputComponents.input_field id={@id} name={@name} label={@label} type="number" value={@value} min={@min} max={@max} step={@step} help={@help} error={@error} disabled={@disabled} readonly={@readonly} {@rest}>
        <:leading><button type="button" data-number-step="-1" disabled={@disabled || @readonly} aria-label={"Decrease " <> @label} aria-controls={@id}>−</button></:leading>
        <:trailing><button type="button" data-number-step="1" disabled={@disabled || @readonly} aria-label={"Increase " <> @label} aria-controls={@id}>+</button></:trailing>
      </InputComponents.input_field>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, default: "Password")
  attr(:disabled, :boolean, default: false)
  attr(:error, :string, default: nil)
  attr(:autocomplete, :string, default: "current-password")
  attr(:rest, :global, include: ~w(required form minlength maxlength placeholder))

  def password_input(assigns) do
    ~H"""
    <div id={@id <> "-reveal"} phx-hook="PasswordReveal"><InputComponents.input_field id={@id} name={@name} label={@label} type="password" disabled={@disabled} error={@error} autocomplete={@autocomplete} {@rest}><:trailing><button type="button" data-password-reveal disabled={@disabled} aria-controls={@id} aria-label="Show password" aria-pressed="false">Show</button></:trailing></InputComponents.input_field></div>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:type, :string, default: "date", values: ~w(date time datetime-local month week))
  attr(:value, :string, default: "")
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:rest, :global, include: ~w(required readonly min max step form))

  def date_field(assigns) do
    ~H"""
    <InputComponents.input_field id={@id} name={@name} label={@label} type={@type} value={@value} help={@help} error={@error} disabled={@disabled} {@rest}/>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:from, :string, default: "")
  attr(:to, :string, default: "")
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:rest, :global, include: ~w(form required))

  def date_range(assigns) do
    ~H"""
    <fieldset class="foundation-date-range" id={@id} disabled={@disabled} aria-describedby={if @error, do: @id <> "-error"}><legend>{@label}</legend><div><.date_field id={@id <> "-from"} name={@name <> "[from]"} label="From" value={@from} max={if @to != "", do: @to} {@rest}/><.date_field id={@id <> "-to"} name={@name <> "[to]"} label="To" value={@to} min={if @from != "", do: @from} {@rest}/></div><p :if={@error} id={@id <> "-error"} class="input-field__error">{@error}</p></fieldset>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:tags, :list, default: [])
  attr(:on_add, :string, default: nil)
  attr(:on_remove, :string, default: nil)
  attr(:target, :any, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:rest, :global, include: ~w(form))

  def tag_input(assigns) do
    ~H"""
    <div id={@id} class="foundation-tags" phx-hook="TagEntry" data-add-event={@on_add} data-target={@target}>
      <label for={@id <> "-entry"}>{@label}</label><ul aria-label={@label}><li :for={tag <- @tags}><input type="hidden" name={@name <> "[]"} value={tag} disabled={@disabled} {@rest}/><span>{tag}</span><button type="button" aria-label={"Remove " <> tag} disabled={@disabled || is_nil(@on_remove)} phx-click={@on_remove} phx-target={@target} phx-value-tag={tag}>×</button></li></ul><input id={@id <> "-entry"} type="text" class="input-field__control" data-tag-entry maxlength="32" disabled={@disabled || is_nil(@on_add)} aria-describedby={@id <> "-help"} placeholder="Add a label…"/><p id={@id <> "-help"} class="input-field__help">Enter adds a label. Up to 8 labels, 32 characters each.</p>
    </div>
    """
  end

  attr(:id, :string, required: true)

  attr(:upload, :any,
    default: nil,
    doc: "LiveView UploadConfig from allow_upload/3; nil renders an explicitly disabled specimen."
  )

  attr(:label, :string, default: "Attach context files")
  attr(:on_cancel, :string, default: "cancel_upload")
  attr(:target, :any, default: nil)

  def file_upload(assigns) do
    ~H"""
    <div id={@id} class="foundation-upload" phx-drop-target={@upload && @upload.ref}>
      <label for={@upload && @upload.ref}>{@label}</label><p>Choose files or drop them here.</p>
      <.live_file_input :if={@upload} upload={@upload} aria-label={@label} phx-target={@target}/>
      <input :if={!@upload} type="file" disabled aria-label={@label}/>
      <p :if={!@upload} class="muted small">Run the interactive foundation lab to upload files.</p>
      <ul :if={@upload}><li :for={entry <- @upload.entries}><span>{entry.client_name}</span><progress value={entry.progress} max="100" aria-label={"Upload " <> entry.client_name}>{entry.progress}%</progress><button type="button" phx-click={@on_cancel} phx-target={@target} phx-value-ref={entry.ref} aria-label={"Cancel " <> entry.client_name}>Cancel</button><p :for={error <- upload_errors(@upload, entry)} role="alert">{upload_error(error)}</p></li></ul>
      <p :for={error <- if(@upload, do: upload_errors(@upload), else: [])} role="alert">{upload_error(error)}</p>
    </div>
    """
  end

  defp upload_error(:too_large), do: "File exceeds the 1 MB demo limit."
  defp upload_error(:too_many_files), do: "Choose at most 3 files."
  defp upload_error(:not_accepted), do: "Choose a .txt, .md, or .json file."
  defp upload_error(_), do: "Upload could not complete. Cancel and choose the file again."
end
