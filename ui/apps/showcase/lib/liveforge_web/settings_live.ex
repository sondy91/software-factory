defmodule LiveforgeWeb.SettingsLive do
  @moduledoc "Local settings preview; no account or provider changes are made."
  use Phoenix.LiveView, layout: false
  import LiveforgeWeb.DirectoryComponents, only: [factory_shell: 1]
  import LiveforgeWeb.SettingsComponents
  import LiveforgeUI.InputComponents
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  import LiveforgeUI.ThemeComponents, only: [theme_picker: 1]

  @defaults %{
    "workspace_name" => "My workspace",
    "timezone" => "UTC",
    "email_updates" => "true",
    "run_alerts" => "true",
    "concurrency" => "4",
    "merge_approval" => "true"
  }
  @timezones ~w(UTC America/New_York America/Chicago America/Denver America/Los_Angeles Europe/London)

  def mount(_, _, socket) do
    {:ok, assign(socket, values: @defaults, saved: @defaults, errors: %{}, notice: nil)}
  end

  def handle_event("settings_change", %{"settings" => params}, socket) when is_map(params) do
    values = normalize(params)
    {:noreply, assign(socket, values: values, errors: validate(values), notice: nil)}
  end

  def handle_event("settings_save", %{"settings" => params}, socket) when is_map(params) do
    values = normalize(params)
    errors = validate(values)

    if errors == %{} do
      {:noreply,
       assign(socket,
         values: values,
         saved: values,
         errors: %{},
         notice: "Settings saved for this preview session."
       )}
    else
      {:noreply, assign(socket, values: values, errors: errors, notice: nil)}
    end
  end

  def handle_event("settings_reset", _, socket) do
    {:noreply,
     assign(socket, values: socket.assigns.saved, errors: %{}, notice: "Changes discarded.")}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  defp normalize(params) do
    %{
      "workspace_name" => params |> text("workspace_name", 101) |> String.trim(),
      "timezone" => text(params, "timezone", 80),
      "email_updates" => if(params["email_updates"] == "true", do: "true", else: "false"),
      "run_alerts" => if(params["run_alerts"] == "true", do: "true", else: "false"),
      "concurrency" => text(params, "concurrency", 8),
      "merge_approval" => if(params["merge_approval"] == "true", do: "true", else: "false")
    }
  end

  defp text(params, key, limit) do
    case params[key] do
      value when is_binary(value) -> String.slice(value, 0, limit)
      _ -> ""
    end
  end

  defp validate(values) do
    %{}
    |> maybe_error("workspace_name", values["workspace_name"] == "", "Enter a workspace name.")
    |> maybe_error(
      "workspace_name",
      String.length(values["workspace_name"]) > 80,
      "Use 80 characters or fewer."
    )
    |> maybe_error("timezone", values["timezone"] not in @timezones, "Choose a valid time zone.")
    |> maybe_error(
      "concurrency",
      values["concurrency"] not in ~w(1 2 3 4 5 6 7 8),
      "Choose between 1 and 8 workers."
    )
  end

  defp maybe_error(errors, key, true, message), do: Map.put(errors, key, message)
  defp maybe_error(errors, _, false, _), do: errors

  def render(assigns) do
    ~H"""
    <.factory_shell current={:settings} title="Settings" subtitle="Manage your workspace preferences and integrations.">
      {render_content(assigns)}
    </.factory_shell>
    """
  end

  def preview do
    %{__changed__: %{}, values: @defaults, saved: @defaults, errors: %{}, notice: nil}
  end

  def render_content(assigns) do
    assigns =
      assigns |> assign(:timezones, @timezones) |> assign_new(:interactive, fn -> true end)

    ~H"""
      <div class="settings-page">
        <p class="settings-preview-note">Preview settings are stored only for this session. No account or integration changes are made.</p>
        <form id="workspace-settings-form" phx-change={if @interactive, do: "settings_change"} phx-submit={if @interactive, do: "settings_save"}>
          <fieldset class="settings-form-fields" disabled={!@interactive}>
          <.settings_section id="settings-general" title="General" description="Set the details used across your workspace.">
            <.setting_row title="Workspace name" description="A friendly name for this workspace.">
              <.input_field id="settings-workspace-name" name="settings[workspace_name]" label="Workspace name" label_hidden
                value={@values["workspace_name"]} maxlength="100" error={@errors["workspace_name"]} />
            </.setting_row>
            <.setting_row title="Time zone" description="Used when displaying dates and times.">
              <.select_field id="settings-timezone" name="settings[timezone]" label="Time zone" label_hidden
                value={@values["timezone"]} options={Enum.map(@timezones, &{&1, &1})} error={@errors["timezone"]} />
            </.setting_row>
          </.settings_section>
          <.settings_section id="settings-execution" title="Execution defaults" description="Set sample defaults for new runs.">
            <.setting_row title="Concurrent workers" description="Maximum number of workers that can run at once.">
              <.select_field id="settings-concurrency" name="settings[concurrency]" label="Concurrent workers" label_hidden
                value={@values["concurrency"]} options={Enum.map(1..8, &{to_string(&1), to_string(&1)})} error={@errors["concurrency"]} />
            </.setting_row>
            <.setting_row title="Require merge approval" description="Ask for explicit approval before merging a pull request.">
              <.switch_field id="settings-merge_approval" name="settings[merge_approval]" label="Require merge approval" label_hidden checked={@values["merge_approval"] == "true"} />
            </.setting_row>
          </.settings_section>
          <.settings_section id="settings-notifications" title="Notifications" description="Choose which updates you would like to receive.">
            <.setting_row title="Email updates" description="Receive a summary of workspace activity.">
              <.switch_field id="settings-email_updates" name="settings[email_updates]" label="Email updates" label_hidden checked={@values["email_updates"] == "true"} />
            </.setting_row>
            <.setting_row title="Run alerts" description="Get notified when a run needs attention.">
              <.switch_field id="settings-run_alerts" name="settings[run_alerts]" label="Run alerts" label_hidden checked={@values["run_alerts"] == "true"} />
            </.setting_row>
          </.settings_section>
          <div class="settings-actions"><p role="status">{if @notice, do: @notice, else: if(@values != @saved, do: "Unsaved changes", else: "No unsaved changes")}</p>
            <.shared_button variant="outline" phx-click="settings_reset" disabled={@values == @saved}>Discard</.shared_button>
            <.shared_button type="submit" disabled={@values == @saved or @errors != %{}}>Save changes</.shared_button>
          </div>
          </fieldset>
        </form>
        <.settings_section id="settings-appearance" title="Appearance" description="Personalize how your workspace looks on this device.">
          <.setting_row title="Accent theme" description="Choose the accent color used throughout the workspace."><.theme_picker id="settings-accent" label="Accent theme" show_label={false}/></.setting_row>
        </.settings_section>
        <.settings_section id="settings-integrations" title="Integrations" description="Connection status for your workspace tools.">
          <.integration_status name="Linear" description="Issue and project tracking." status={:connected}>
            <a class="directory-action" href="#settings-connection-info" aria-label="Manage Linear (preview)">Manage</a>
          </.integration_status>
          <.integration_status name="GitHub" description="Repositories, pull requests, and checks." status={:attention}>
            <a class="directory-action" href="#settings-connection-info" aria-label="Manage GitHub (preview)">Manage</a>
          </.integration_status>
          <.integration_status name="Model provider" description="Model configuration for workers." status={:disconnected}/>
          <p id="settings-connection-info" class="settings-integration-note">These statuses are examples. Provider management and credential entry require a connected application.</p>
        </.settings_section>
      </div>
    """
  end
end
