defmodule Liveforge.EvidenceTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Evidence
  alias LiveforgeWeb.EvidenceComponents

  test "selection is known, canonical, bounded, and unique" do
    data = %{
      sources: [%{id: "a"}, %{id: "a"}, %{id: <<255>>}, %{id: String.duplicate("x", 81)}],
      selected_id: "a"
    }

    assert %{sources: [%{id: "a"}], invalid: true, selected_id: "a"} = Evidence.normalize(data)
    assert Evidence.normalize(%{data | selected_id: "missing"}).selected_id == nil
    assert Evidence.normalize(%{sources: Enum.map(1..31, &%{id: "#{&1}"})}).invalid
    assert Evidence.normalize(%{sources: nil}).invalid
    assert Evidence.normalize(nil).invalid
  end

  test "renders escaped evidence and only allowlisted URLs as links" do
    data = %{
      sources: [
        %{
          id: "x",
          title: "<script>",
          excerpt: "<img src=x>",
          path: "<b>",
          provenance: "<i>",
          url: "javascript:alert(1)"
        },
        %{id: "y", url: "/gallery/verification_checks"}
      ],
      selected_id: "x"
    }

    html = render_component(&EvidenceComponents.sources/1, %{id: "sources", data: data})
    assert html =~ "&lt;script&gt;"
    assert html =~ "&lt;img"
    refute html =~ "<script>"
    refute html =~ "href=\"javascript:"
    assert html =~ "href=\"/gallery/verification_checks\""
    html = render_component(&EvidenceComponents.inline_citation/1, %{id: "citation", data: data})
    assert html =~ "&lt;img"
    assert html =~ "<details"

    assert render_component(&EvidenceComponents.inline_citation/1, %{
             id: "missing",
             data: %{data | selected_id: "z"}
           }) =~ "Source unavailable"
  end

  test "improper source lists are bounded and marked invalid" do
    snapshot = Evidence.normalize(%{sources: [%{id: "known"} | :bad_tail], selected_id: "known"})
    assert snapshot.invalid
    assert [%{id: "known"}] = snapshot.sources
    assert snapshot.selected_id == "known"
    assert Evidence.select([%{id: "known"} | :bad_tail], "missing") == nil
  end

  test "URL truncation and caller flags cannot authorize a link" do
    raw = "/gallery/plan" <> "x" <> String.duplicate("\u0301", 500)
    assert byte_size(raw) < 8_192
    snapshot = Evidence.normalize(%{sources: [%{id: "a", url: raw}], selected_id: "a"})
    assert [%{url: %{value: "/gallery/plan", allowed: false}}] = snapshot.sources

    # Re-normalization must not turn the truncated display text into a link.
    assert [%{url: %{allowed: false}}] = Evidence.normalize(snapshot).sources
    html = render_component(&EvidenceComponents.sources/1, %{id: "sources", data: snapshot})
    refute html =~ "href=\"/gallery/plan\""

    forged =
      Evidence.normalize(%{
        sources: [%{id: "a", url: %{value: "https://example.invalid", allowed: true}}]
      })

    assert [%{url: %{allowed: false}}] = forged.sources

    assert [%{url: %{allowed: true}}] =
             Evidence.normalize(%{sources: [%{id: "a", url: "/gallery/plan"}]}).sources
  end

  test "oversized and invalid fields fall back, and accepted sub-binaries detach" do
    parent = String.duplicate("a", 80) <> String.duplicate("b", 20_000_000)
    id = binary_part(parent, 0, 80)
    assert :binary.referenced_byte_size(id) > 80
    source = %{id: id, title: id, excerpt: String.duplicate("x", 8193), path: <<255>>, url: id}
    snapshot = Evidence.normalize(%{sources: [source], selected_id: id})
    [normalized] = snapshot.sources

    for value <- [normalized.id, normalized.title, normalized.url.value, snapshot.selected_id] do
      assert :binary.referenced_byte_size(value) == byte_size(value)
    end

    assert normalized.excerpt == ""
    assert normalized.path == ""
  end

  test "fixture variants have deterministic defaults" do
    for name <- ~w(sources inline_citation) do
      assert Evidence.attributes(name, "unknown") == Evidence.attributes(name, "default")
      assert Evidence.attributes(name, "empty").data.sources == []
    end

    assert Evidence.attributes("unknown", "default") == %{}
  end
end
