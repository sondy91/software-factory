defmodule LiveforgeUI do
  @moduledoc """
  Reusable Phoenix LiveView foundations.

  `use LiveforgeUI` inside a module that uses Phoenix.Component or Phoenix.LiveView
  imports the public component functions. Use qualified modules for selective imports.
  Wrap consumers in `.liveforge-ui` and load the matching CSS and hook bundle.
  State, authorization, forms, uploads and application events belong to the consumer.
  """
  defmacro __using__(_opts) do
    quote do
      import LiveforgeUI.BrandComponents
      import LiveforgeUI.InputComponents
      import LiveforgeUI.CardComponents
      import LiveforgeUI.ChoiceComponents
      import LiveforgeUI.InteractiveComponents
      import LiveforgeUI.DisclosureComponents
      import LiveforgeUI.DisplayComponents
      import LiveforgeUI.StructureComponents
      import LiveforgeUI.ControlPrimitives
      import LiveforgeUI.UtilityPrimitives
      import LiveforgeUI.FormPrimitives
      import LiveforgeUI.ThemeComponents
      import LiveforgeUI.Icons
    end
  end

  def version, do: "0.1.0"
end
