defmodule Liveforge.ArtifactsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Artifacts
  alias LiveforgeWeb.ArtifactComponents

  test "selection accepts only known IDs and retains a valid selection" do
    entries = Artifacts.samples()
    assert Artifacts.select(entries, "report-142", "patch-142") == "patch-142"
    assert Artifacts.select(entries, "report-142", "forged") == "report-142"
    assert Artifacts.select(entries, nil, "forged") == "report-142"
    assert Artifacts.select([], nil, "forged") == nil
  end

  test "normalization bounds records and text and rejects malformed or duplicate IDs" do
    input =
      [
        %{id: "ok", name: String.duplicate("👩‍💻", 200), preview: String.duplicate("x", 9000)},
        %{id: "ok"},
        %{id: String.duplicate("a", 81)},
        %{id: <<255>>},
        nil
      ] ++ Enum.map(1..40, &%{id: "id-#{&1}"})

    result = Artifacts.normalize(input)
    assert length(result) <= 30
    assert Enum.count(result, &(&1.id == "ok")) == 1
    assert String.length(hd(result).name) <= 100
    assert byte_size(hd(result).name) <= 400
    assert byte_size(hd(result).preview) <= 32_000
    assert String.length(hd(result).preview) == 8000

    assert Artifacts.normalize([%{id: "good", name: <<255>>}]) |> hd() |> Map.get(:name) ==
             "Untitled artifact"
  end

  test "oversized values are bounded and detached from their source binaries" do
    huge = String.duplicate("x", 20_000_000)
    borrowed_id = binary_part("id-1" <> huge, 0, 4)
    [item] = Artifacts.normalize([%{id: borrowed_id, preview: huge}])
    assert byte_size(item.preview) == 8_000
    assert :binary.referenced_byte_size(item.preview) == 8_000
    assert :binary.referenced_byte_size(item.id) <= 64

    long_id = String.duplicate("z", 80)
    borrowed_selection = binary_part(long_id <> huge, 0, 80)
    selected = Artifacts.select([%{id: long_id}], nil, borrowed_selection)
    assert selected == long_id
    assert :binary.referenced_byte_size(selected) == 80
    retained = Artifacts.select([%{id: long_id}], borrowed_selection, "unknown")
    assert :binary.referenced_byte_size(retained) == 80

    # Invalid data inside the inspected prefix is rejected. Bytes beyond the
    # prefix are deliberately not scanned, and a split UTF-8 codepoint is dropped.
    assert hd(Artifacts.normalize([%{id: "bad", preview: <<255>> <> huge}])).preview == nil

    assert hd(Artifacts.normalize([%{id: "later", preview: huge <> <<255>>}])).preview ==
             String.duplicate("x", 8_000)

    cut = String.duplicate("a", 31_999) <> "€" <> "tail"
    assert String.valid?(hd(Artifacts.normalize([%{id: "cut", preview: cut}])).preview)
  end

  test "renders escaped preview, safe links, metadata, and alternate states" do
    item = %{
      id: "safe",
      name: "<script>bad</script>",
      preview: "<img src=x onerror=alert(1)>",
      session: "https://evil.example",
      kind: :patch
    }

    html =
      render_component(&ArtifactComponents.artifact_browser/1, %{id: "browser", artifacts: [item]})

    assert html =~ "&lt;script&gt;"
    assert html =~ "&lt;img"
    refute html =~ "<script>"
    refute html =~ "href=\"https://evil.example"
    assert html =~ "Unknown"
    assert html =~ "Plain text"

    for {variant, expected} <- [
          {"default", "Regression test log"},
          {"empty", "No artifacts yet"},
          {"failed", "could not be loaded"},
          {"unknown", "Unknown type"}
        ] do
      assert render_component(
               &ArtifactComponents.artifact_browser/1,
               Artifacts.attributes("artifact_browser", variant)
             ) =~ expected
    end

    assert render_component(
             &ArtifactComponents.artifact_browser/1,
             Artifacts.attributes("artifact_browser", "default")
           ) =~ "href=\"/sessions/sf-142\""
  end
end
