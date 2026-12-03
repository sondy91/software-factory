defmodule Liveforge.PromptTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Prompt
  alias LiveforgeWeb.PromptComponents

  defp state, do: Prompt.attributes("prompt_input", "default").state

  defp submit(text \\ "Hello"),
    do: %{"action" => "submit", "text" => text, "model" => "atlas", "web_search" => "true"}

  test "sample references are canonical, unique, removable, and receipts bounded" do
    s = Prompt.transition(state(), %{"action" => "add", "id" => "brief"})
    s = Prompt.transition(s, %{"action" => "add", "id" => "brief"})
    s = Prompt.transition(s, %{"action" => "add", "id" => "../../file"})
    assert s.attachments == ["brief"]
    s = Prompt.transition(s, submit())

    assert [%{text: "Hello", model: "atlas", web_search: true, attachments: ["brief"]}] =
             s.receipts

    assert s.text == "" and s.attachments == [] and s.revision == 1
    s = Enum.reduce(1..10, s, fn _, acc -> Prompt.transition(acc, submit()) end)
    assert length(s.receipts) == 5
    s = Prompt.transition(s, %{"action" => "add", "id" => "report"})
    assert Prompt.transition(s, %{"action" => "remove", "id" => "report"}).attachments == []
  end

  test "validates model, text, malformed values, and unavailable state" do
    assert Prompt.transition(state(), submit(" ")).error == "Enter a prompt."

    assert Prompt.transition(state(), submit(String.duplicate("x", 8_001))).error ==
             "Prompt is too long or invalid."

    assert Prompt.transition(state(), submit(<<255>>)).error == "Prompt is too long or invalid."

    assert Prompt.transition(state(), Map.put(submit(), "model", "unknown")).error ==
             "Choose a known model."

    assert Prompt.transition(state(), nil) == state()

    for restriction <- [%{state() | connected: false}, %{state() | read_only: true}],
        action <- [
          submit(),
          %{"action" => "add", "id" => "brief"},
          %{"action" => "prefill", "text" => "x"}
        ] do
      result = Prompt.transition(restriction, action)
      assert result.error == "Composer is unavailable."

      assert result.text == restriction.text and result.attachments == [] and
               result.receipts == []
    end
  end

  test "normalization detaches accepted error messages" do
    message = "Composer is unavailable."
    backing = String.duplicate("x", 10_000) <> message <> String.duplicate("y", 10_000)
    borrowed = binary_part(backing, 10_000, byte_size(message))
    normalized = Prompt.normalize(%{state() | error: borrowed})
    assert normalized.error == message
    assert :binary.referenced_byte_size(normalized.error) < byte_size(backing)
  end

  test "copies borrowed input, rejects unsafe data and escapes rendered receipt" do
    big = String.duplicate("z", 10_000) <> "<script>" <> String.duplicate("x", 100) <> String.duplicate("z", 10_000)
    borrowed = binary_part(big, 10_000, 108)
    s = Prompt.transition(state(), submit(borrowed))
    assert :binary.referenced_byte_size(hd(s.receipts).text) == byte_size(borrowed)
    html = render_component(&PromptComponents.prompt_input/1, %{id: "composer", state: s})
    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>"
    assert html =~ "prompt_submit" and html =~ "prompt_change"
    assert html =~ "Add sample context" and html =~ "no file upload"
    assert html =~ "hero-arrow-up"
  end
end
