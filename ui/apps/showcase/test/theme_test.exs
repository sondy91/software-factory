defmodule LiveforgeUI.ThemeTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias LiveforgeUI.Theme
  alias LiveforgeUI.ThemeComponents

  test "registry and browser allowlist agree" do
    js = File.read!("../../packages/liveforge_ui/assets/js/theme.js")
    [_, values] = Regex.run(~r/ACCENT_KEYS = Object.freeze\(\[([^\]]+)\]\)/, js)
    browser_keys = Regex.scan(~r/"([^"]+)"/, values, capture: :all_but_first) |> List.flatten()
    assert Theme.keys() == browser_keys
    assert Theme.normalize("unknown") == "neutral"
    assert Theme.normalize(nil) == "neutral"
    assert Enum.all?(Theme.keys(), &Theme.valid?/1)
  end

  test "renders an accessible picker with all options" do
    html = render_component(&ThemeComponents.theme_picker/1, %{id: "accent"})
    assert html =~ ~s(phx-hook="ThemePicker")
    assert html =~ ~s(for="accent")
    assert html =~ "data-accent-select"
    for key <- Theme.keys(), do: assert(html =~ ~s(value="#{key}"))
  end
end
