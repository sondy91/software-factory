defmodule LiveforgeWeb.DisplayExamples do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeUI.DisplayComponents

  attr(:name, :string, required: true)
  attr(:variant, :string, required: true)
  attr(:values, :map, required: true)
  attr(:interactive, :boolean, default: false)
  attr(:example_id, :string, required: true)

  def example(%{name: "badge"} = assigns) do
    ~H"""
    <div class="display-examples">
      <.badge variant={if @variant in ~w(solid soft), do: @variant, else: "outline"}>Queued</.badge>
      <.badge tone="success" dot>Verified</.badge>
      <.badge tone="warning" dot>Needs review</.badge>
      <.badge tone="danger" dot>Failed</.badge>
      <.badge size="sm">Small</.badge>
    </div>
    """
  end

  def example(%{name: "avatar"} = assigns) do
    ~H"""
    <div class="display-examples">
      <.avatar id={@example_id <> "-sm"} name="Alex Smith" size="sm" />
      <.avatar id={@example_id <> "-md"} name="Review Worker" />
      <.avatar id={@example_id <> "-lg"} name="Build Agent" size="lg" src={if @variant == "image", do: "/images/avatar-geometric.svg", else: if(@variant == "fallback", do: "/images/missing-avatar.svg")} />
    </div>
    """
  end

  def example(%{name: "separator"} = assigns) do
    ~H"""
    <div :if={@variant != "vertical"}><span>Execution details</span><.separator decorative={@variant != "semantic"}/><span class="muted small">Review metadata</span></div>
    <div :if={@variant == "vertical"} class="display-examples"><span>Source</span><.separator orientation="vertical" decorative={false}/><span>Changes</span></div>
    """
  end

  def example(%{name: "progress"} = assigns) do
    ~H"""
    <div class="display-loading">
      <p class="muted small">{case @variant do "indeterminate" -> "Preparing verification…"; "complete" -> "Verification complete"; "zero" -> "Waiting to start"; _ -> "Verifying changed modules · 42%" end}</p>
      <.progress label="Verification progress" value={case @variant do "indeterminate" -> nil; "complete" -> 100; "zero" -> 0; _ -> 42 end}/>
    </div>
    """
  end

  def example(%{name: "skeleton"} = assigns) do
    ~H"""
    <div class="display-loading" aria-busy="true" role="status" aria-label="Loading verification results">
      <span class="sr-only">Loading verification results</span>
      <.skeleton shape={if @variant == "circle", do: "circle", else: "block"} animation={if @variant == "static", do: "none", else: "pulse"}/>
      <.skeleton animation={if @variant == "static", do: "none", else: "pulse"}/>
      <.skeleton animation={if @variant == "static", do: "none", else: "pulse"} class="display-short-line"/>
    </div>
    """
  end

  def example(%{name: "empty_state"} = assigns) do
    ~H"""
    <.empty_state id={@example_id} title={if @variant == "filtered", do: "No matching results", else: "No verification reports yet"}
      description={if @variant == "filtered", do: "Try another search or remove a filter.", else: "Reports will appear here after a run completes verification."}>
      <:icon><span>◇</span></:icon>
      <:actions :if={@variant != "minimal"}><a class="interactive-trigger" href="/gallery/verification_checks">Inspect example report</a></:actions>
    </.empty_state>
    """
  end

  def example(%{name: "pagination"} = assigns) do
    total =
      case assigns.variant do
        "single" -> 1
        "large" -> 10000
        _ -> 10
      end

    page = assigns.values["page"] |> Liveforge.PrimitivesDemo.page_number() |> min(total)
    assigns = assign(assigns, page: page, total: total)

    ~H"""
    <div>
      <.pagination id={@example_id} label="Verification report pages" page={@page} total_pages={@total}
        path={"/gallery/pagination?variant=#{@variant}&page=:page"} on_change={if @interactive, do: "primitive_page"} />
      <p class="display-page" aria-live="polite">Page {@page} of {@total} · reports {(@page - 1) * 5 + 1}–{@page * 5}</p>
    </div>
    """
  end
end
