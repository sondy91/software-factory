defmodule LiveforgeWeb.FoundationLabLive do
  @moduledoc "Interactive acceptance fixtures for the generic foundation APIs. Upload bytes are hashed then discarded, never published."
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.UtilityPrimitives
  import LiveforgeUI.FormPrimitives
  import LiveforgeUI.InputComponents, only: [checkbox_field: 1]
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  import LiveforgeUI.ThemeComponents

  def mount(_, _, socket) do
    {:ok,
     socket
     |> assign(
       form: settings_form(%{}),
       submitted: false,
       notice: "Preview workspace · changes stay in this session.",
       tags: ["authentication", "regression"],
       selected: nil,
       expanded: ["lib"],
       follow: true,
       show_time: true,
       view: "compact",
       range: %{"from" => "2026-12-01", "to" => "2026-12-02"},
       range_error: nil,
       selected_rows: ["auth"],
       upload_receipts: [],
       composer_value: "",
       messages: []
     )
     |> allow_upload(:context,
       accept: ~w(.txt .md .json),
       max_entries: 3,
       max_file_size: 1_000_000
     )}
  end

  def settings_form(params) do
    {%{name: "Preview workspace", workers: 4}, %{name: :string, workers: :integer}}
    |> Ecto.Changeset.cast(params, [:name, :workers])
    |> Ecto.Changeset.validate_required([:name, :workers])
    |> Ecto.Changeset.validate_length(:name, max: 80)
    |> Ecto.Changeset.validate_number(:workers,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: 8
    )
    |> Map.put(:action, :validate)
    |> to_form(as: :settings)
  end

  def handle_event("lab_validate", %{"settings" => params}, socket) when is_map(params) do
    {:noreply, assign(socket, :form, settings_form(Map.take(params, ~w(name workers _unused_name _unused_workers))))}
  end

  def handle_event("lab_save", %{"settings" => params}, socket) when is_map(params) do
    form = settings_form(Map.take(params, ~w(name workers _unused_name _unused_workers)))

    socket =
      assign(socket,
        form: form,
        submitted: true,
        notice:
          if(form.source.valid?,
            do: "Preview settings accepted.",
            else: "Review the highlighted fields."
          )
      )

    {:noreply,
     if(form.source.valid?,
       do: notify(socket, :success, title: "Settings accepted", description: "Preview only."),
       else: socket
     )}
  end

  def handle_event("lab_range", %{"period" => %{"from" => from, "to" => to}}, socket)
      when is_binary(from) and is_binary(to) do
    case {Date.from_iso8601(from), Date.from_iso8601(to)} do
      {{:ok, first}, {:ok, last}} ->
        {:noreply,
         assign(socket,
           range: %{"from" => from, "to" => to},
           range_error:
             if(Date.compare(first, last) == :gt, do: "End date must be on or after start date.")
         )}

      _ ->
        {:noreply, assign(socket, :range_error, "Choose both dates.")}
    end
  end

  def handle_event("lab_tag_add", %{"tag" => tag}, socket) when is_binary(tag) do
    tag = String.trim(tag)

    accepted =
      String.valid?(tag) and String.length(tag) in 1..32 and length(socket.assigns.tags) < 8 and
        tag not in socket.assigns.tags and !String.contains?(tag, ["\n", "\r", "\0"])

    socket =
      if accepted,
        do: update(socket, :tags, &(&1 ++ [tag])),
        else:
          assign(socket, :notice, "Use a unique label of 1–32 characters, with at most 8 labels.")

    {:reply, %{accepted: accepted}, socket}
  end

  def handle_event("lab_tag_remove", %{"tag" => tag}, socket),
    do: {:noreply, update(socket, :tags, &List.delete(&1, tag))}

  def handle_event("lab_tree_expand", %{"id" => "lib"}, socket),
    do:
      {:noreply,
       update(socket, :expanded, fn ids ->
         if "lib" in ids, do: List.delete(ids, "lib"), else: ids ++ ["lib"]
       end)}

  def handle_event("lab_tree_select", %{"id" => id}, socket)
      when id in ~w(lib session.ex worker.ex mix.exs),
      do: {:noreply, assign(socket, :selected, id)}

  def handle_event("lab_follow", _, socket), do: {:noreply, update(socket, :follow, &(!&1))}
  def handle_event("lab_time", _, socket), do: {:noreply, update(socket, :show_time, &(!&1))}

  def handle_event("lab_view", %{"value" => value}, socket) when value in ~w(compact detailed),
    do: {:noreply, assign(socket, :view, value)}

  def handle_event("lab_rows", %{"row" => rows}, socket) do
    {:noreply,
     assign(socket, :selected_rows, Enum.filter(~w(auth worker logs), &(&1 in List.wrap(rows))))}
  end

  def handle_event("lab_select_all", %{"selection" => value}, socket),
    do:
      {:noreply,
       assign(socket, :selected_rows, if(value == "true", do: ~w(auth worker logs), else: []))}

  def handle_event("lab_toast", _, socket),
    do:
      {:noreply,
       notify(socket, :success,
         title: "Preview check complete",
         description: "All changes remain local."
       )}

  def handle_event("lab_upload_validate", _, socket), do: {:noreply, socket}

  def handle_event("lab_upload_cancel", %{"ref" => ref}, socket) do
    if Enum.any?(socket.assigns.uploads.context.entries, &(&1.ref == ref)),
      do: {:noreply, cancel_upload(socket, :context, ref)},
      else: {:noreply, socket}
  end

  def handle_event("lab_upload_save", _, socket) do
    {completed, pending} = uploaded_entries(socket, :context)

    if pending != [] or completed == [] or upload_errors(socket.assigns.uploads.context) != [] do
      {:noreply,
       assign(socket, :notice, "Wait for valid uploads to finish before accepting files.")}
    else
      receipts =
        consume_uploaded_entries(socket, :context, fn %{path: path}, entry ->
          {:ok, upload_receipt(path, entry)}
        end)

      {:noreply,
       assign(socket,
         upload_receipts: Enum.take(receipts ++ socket.assigns.upload_receipts, 6),
         notice: "Files received and hashed; demo bytes discarded."
       )}
    end
  end

  def handle_event("lab_message", %{"message" => message}, socket) when is_binary(message) do
    text = String.trim(message)

    if String.length(text) in 1..500,
      do:
        {:noreply,
         assign(socket,
           messages: Enum.take(socket.assigns.messages ++ [text], -5),
           composer_value: ""
         )
         |> push_event("foundation:composer-clear", %{id: "lab-message-form"})},
      else: {:noreply, assign(socket, :notice, "Enter 1–500 characters.")}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  @doc false
  def upload_receipt(path, entry) do
    digest =
      File.stream!(path, 64_000)
      |> Enum.reduce(:crypto.hash_init(:sha256), &:crypto.hash_update(&2, &1))
      |> :crypto.hash_final()
      |> Base.encode16(case: :lower)

    %{name: String.slice(entry.client_name, 0, 120), bytes: entry.client_size, sha256: digest}
  end

  defp summary(form) do
    Enum.flat_map(form.errors, fn {field, error} ->
      [
        %{
          id: form[field].id,
          message: "#{Phoenix.Naming.humanize(field)} #{translate_error(error)}"
        }
      ]
    end)
  end

  def render(assigns) do
    ~H"""
    <div id="workspace" class="workspace liveforge-ui" phx-hook="Workspace" data-theme="dark" data-accent="neutral">
      <header class="topbar"><nav class="row" aria-label="Library"><a href="/foundations">Foundations</a><a href="/gallery">Gallery</a><a href="/storybook">Storybook</a></nav><div class="controls"><span id="connection" role="status"></span><.theme_picker id="lab-theme"/><button type="button" data-theme-toggle>Theme</button></div></header>
      <main class="foundation-lab"><h1>Foundation interaction lab</h1><p class="muted">Reusable APIs with real LiveView events. Preview settings and file receipts are session-local.</p><p class="lab-notice" role="status" id="lab-notice">{@notice}</p>
        <div class="lab-grid">
          <article><h2>Validated settings</h2><.form for={@form} id="lab-settings" phx-change="lab_validate" phx-submit="lab_save">
            <.error_summary :if={@submitted} id="lab-summary" errors={summary(@form)}/>
            <.form_control field={@form[:name]} label="Workspace name" required show_errors={@submitted}/>
            <.number_input id={@form[:workers].id} name={@form[:workers].name} label="Worker limit" value={@form[:workers].value} min={1} max={8} error={if @submitted && @form[:workers].errors != [], do: Enum.map_join(@form[:workers].errors, ". ", &translate_error/1)}/>
            <.shared_button type="submit">Save preview settings</.shared_button>
          </.form><.password_input id="lab-password" name="password" placeholder="Try password visibility"/></article>
          <article><h2>Dates and labels</h2><form id="lab-range-form" phx-change="lab_range" phx-submit="lab_range"><.date_range id="lab-range" name="period" label="Run history window" from={@range["from"]} to={@range["to"]} error={@range_error}/><.shared_button type="submit" variant="outline">Apply range</.shared_button></form><.tag_input id="lab-tags" name="labels" label="Task labels" tags={@tags} on_add="lab_tag_add" on_remove="lab_tag_remove"/></article>
          <article><h2>File context</h2><form id="lab-upload-form" phx-change="lab_upload_validate" phx-submit="lab_upload_save"><.file_upload id="lab-files" upload={@uploads.context} on_cancel="lab_upload_cancel"/><p class="muted small">Up to 3 text, Markdown or JSON files, 1 MB each. No content is published or retained.</p><.shared_button type="submit">Accept uploaded files</.shared_button></form><ul><li :for={receipt <- @upload_receipts}>{receipt.name} · {receipt.bytes} bytes <code>{String.slice(receipt.sha256, 0, 12)}</code></li></ul></article>
          <article><h2>Tree and persistent expansion</h2><.tree_view id="lab-tree" label="Project files" items={LiveforgeWeb.ExtensionExamples.tree_items()} selected={@selected} expanded={@expanded} on_expand="lab_tree_expand" on_select="lab_tree_select"/><p class="muted small">Selected: {@selected || "None"}. Toggle another control to patch this page.</p></article>
          <article><h2>Selection and toolbars</h2><form id="lab-all-form" phx-change="lab_select_all"><.checkbox_field id="lab-all" name="selection" label="Select all tasks" checked={length(@selected_rows) == 3} indeterminate={length(@selected_rows) in 1..2}/></form><form id="lab-rows-form" phx-change="lab_rows"><label :for={row <- ~w(auth worker logs)} class="input-field__choice"><input type="checkbox" name="row[]" value={row} checked={row in @selected_rows}/>{row}</label><input type="hidden" name="row[]" value=""/></form><.toolbar id="lab-toolbar" label="Output preferences"><.toggle pressed={@follow} phx-click="lab_follow">Follow output</.toggle><.toggle pressed={@show_time} phx-click="lab_time">Timestamps</.toggle><.toggle disabled>Unavailable</.toggle></.toolbar><p class="muted small">Arrow keys, Home and End move toolbar focus.</p></article>
          <article><h2>Reusable conversation parts</h2><.message :for={message <- @messages} role="user">{message}</.message><form id="lab-message-form" phx-hook="ComposerReset" phx-submit="lab_message"><.composer id="lab-message" value={@composer_value} maxlength="500"><:actions><.shared_button type="submit">Send context</.shared_button></:actions></.composer></form></article>
          <article><h2>Commands and feedback</h2><.command_menu id="lab-command"><.command_item value="Show toast" phx-click="lab_toast">Show toast</.command_item><.command_item value="Open foundations" href="/foundations">Open foundations</.command_item></.command_menu><.context_menu id="lab-context"><:trigger><div class="foundation-upload">Preferences · right-click or Shift+F10</div></:trigger><.menu_choice label="Follow output" checked={@follow} phx-click="lab_follow"/><.menu_separator/><.menu_group label="Density"><.menu_choice label="Compact" kind="radio" checked={@view == "compact"} phx-click="lab_view" phx-value-value="compact"/><.menu_choice label="Detailed" kind="radio" checked={@view == "detailed"} phx-click="lab_view" phx-value-value="detailed"/></.menu_group></.context_menu><.shared_button variant="outline" phx-click="lab_toast">Show toast</.shared_button><.copy_button id="lab-copy" text="mix test test/liveforge_web/foundation_extensions_test.exs"/><.collapsible id="lab-details" label="Interaction notes"><p>Toolbar, copy, password reveal and numeric stepping stay local. Submitted values and tree selection are server-owned.</p></.collapsible></article>
        </div><.toast_region id="lab-toasts"/>
      </main>
    </div>
    """
  end
end
