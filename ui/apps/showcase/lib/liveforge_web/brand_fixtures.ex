defmodule LiveforgeWeb.BrandFixtures do
  @moduledoc false
  def fixture("brand_logo", variant) do
    Map.merge(
      %{id: "brand-logo-#{variant}"},
      case variant do
        "mark" -> %{variant: "mark"}
        "sigil" -> %{variant: "mark", mark: "sigil"}
        _ -> %{}
      end
    )
  end

  def fixture("loading_indicator", variant) do
    Map.merge(
      %{id: "loading-#{variant}"},
      case variant do
        "brand" -> %{variant: "brand"}
        "small" -> %{size: "sm"}
        _ -> %{}
      end
    )
  end

  def fixture("form_field", variant) do
    Map.merge(
      %{id: "field-#{variant}", name: "field", label: "Name"},
      case variant do
        "email" -> %{type: "email", label: "Email", autocomplete: "email"}
        "password" -> %{type: "password", label: "Password", autocomplete: "current-password"}
        "invalid" -> %{error: "Please enter a value.", help: "This field is required."}
        "disabled" -> %{disabled: true}
        _ -> %{}
      end
    )
  end

  def fixture("button", variant) do
    case variant do
      "primary" -> %{variant: "primary"}
      "outline" -> %{variant: "outline"}
      "ghost" -> %{variant: "ghost"}
      "danger" -> %{variant: "danger"}
      "sm" -> %{size: "sm"}
      "md" -> %{size: "md"}
      "lg" -> %{size: "lg"}
      "icon-only" -> %{icon_only: true, label: "Open settings"}
      "loading" -> %{loading: true}
      "disabled" -> %{disabled: true}
      _ -> %{}
    end
  end
end
