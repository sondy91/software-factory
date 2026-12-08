defmodule LiveforgeUI.PackageTest do
  use ExUnit.Case
  use Phoenix.Component
  use LiveforgeUI
  import Phoenix.LiveViewTest

  test "the public import surface renders a generic library without fixtures" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <div class="liveforge-ui"><.card id="package-card" title="Reusable"><.input_field id="name" name="name" label="Name"/><.shared_button>Continue</.shared_button><.date_range id="period" name="period" label="Period"/><.brand_logo id="logo"/></.card></div>
      """)

    assert html =~ "Reusable"
    assert html =~ "Workspace"
    refute html =~ "Software Factory"
    assert html =~ "period[from]"
  end

  test "56 primitive APIs are exported and there is no library supervisor or fixture API" do
    registry =
      Path.expand("../registry/components.json", __DIR__) |> File.read!() |> Jason.decode!()

    assert length(registry["components"]) == 56

    for entry <- registry["components"] do
      module = Module.concat([entry["module"]])
      Code.ensure_loaded!(module)
      assert function_exported?(module, String.to_existing_atom(entry["function"]), 1)
    end

    refute function_exported?(LiveforgeUI.BrandComponents, :fixture, 2)
    assert Application.spec(:liveforge_ui, :mod) == []
  end

  test "package modules have no showcase dependencies or local vendor paths" do
    for source <- Path.wildcard(Path.expand("../lib/**/*.ex", __DIR__)) do
      text = File.read!(source)
      refute text =~ "LiveforgeWeb."
      refute text =~ "Liveforge.Simulator"
      refute text =~ "BrandFixtures"
    end

    mix = File.read!(Path.expand("../mix.exs", __DIR__))
    refute mix =~ "path:"
    refute mix =~ "phoenix_storybook"
  end
end
