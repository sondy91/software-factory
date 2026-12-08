defmodule LiveforgeWeb.DirectoryComponents do
  @moduledoc "Application shell and directory compositions for the factory preview."

  use Phoenix.Component
  import LiveforgeUI.StructureComponents, only: [breadcrumb: 1]
  import LiveforgeUI.BrandComponents, only: [brand_logo: 1]
  import LiveforgeUI.ThemeComponents

  @pages [
    {:overview, "Overview", "/factory"},
    {:tasks, "Tasks", "/factory/tasks"},
    {:agents, "Agents", "/factory/agents"},
    {:runs, "Runs", "/factory/runs"},
    {:pull_requests, "Pull requests", "/factory/pull-requests"},
    {:inbox, "Inbox", "/factory/inbox"},
    {:settings, "Settings", "/factory/settings"}
  ]

  attr(:current, :atom, required: true)
  attr(:title, :string, required: true)
  attr(:subtitle, :string, default: nil)
  slot(:inner_block, required: true)
  slot(:action)

  def factory_shell(assigns) do
    assigns = assign(assigns, :pages, @pages)

    ~H"""
    <div id="workspace" class="workspace factory-directory-shell" phx-hook="Workspace" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <div class="factory-shell">
        <aside class="directory-navigation">
          <a href="/factory" class="directory-brand"><.brand_logo id="directory-brand" name="Software Factory" /></a>
          <nav aria-label="Factory navigation">
            <a :for={{key, name, path} <- @pages} href={path} aria-current={if @current == key, do: "page"}>{name}</a>
          </nav>
        </aside>
        <div class="directory-content">
          <header class="topbar directory-topbar">
            <a href="/gallery" class="small muted">Component catalog</a>
            <div class="controls">
              <span id="connection" role="status" aria-live="polite"></span>
              <.theme_picker id="directory-accent" />
              <button type="button" data-theme-toggle aria-label="Toggle light or dark theme">Theme</button>
            </div>
          </header>
          <main id="main" class="directory-page">
            <.breadcrumb id="directory-breadcrumbs" items={[{"Workspace", "/factory"}, {@title, nil}]}/>
            <header class="directory-heading">
              <div><h1>{@title}</h1><p :if={@subtitle} class="muted">{@subtitle}</p></div>
              {render_slot(@action)}
            </header>
            {render_slot(@inner_block)}
          </main>
        </div>
      </div>
    </div>
    """
  end
end
