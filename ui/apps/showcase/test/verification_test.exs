defmodule Liveforge.VerificationTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Verification
  alias LiveforgeWeb.VerificationComponents

  defp check(id, status, required \\ true),
    do: %{id: id, name: id, kind: :test, required: required, status: status}

  test "required checks determine the summary, including missing and empty sets" do
    assert Verification.normalize(%{checks: []}).status == :incomplete

    assert Verification.normalize(%{checks: [check("a", :passed)], required_ids: ["a", "b"]}).status ==
             :incomplete

    for status <- [:unknown, :skipped] do
      assert Verification.normalize(%{checks: [check("a", status)]}).status == :incomplete
    end

    assert Verification.normalize(%{checks: [check("a", :failed), check("b", :running)]}).status ==
             :blocked

    assert Verification.normalize(%{checks: [check("a", :running)]}).status == :checking
    assert Verification.normalize(%{checks: [check("a", :pending)]}).status == :checking

    assert Verification.normalize(%{checks: [check("a", :passed), check("b", :failed, false)]}).status ==
             :passed

    assert Verification.normalize(%{checks: [check("a", :passed, false)]}).status == :incomplete
  end

  test "bad, duplicate, over-limit or non-UTF8 identifiers cannot produce a passed summary" do
    good = check("a", :passed)

    for bad <- [
          nil,
          %{id: <<255>>, status: :passed},
          check(String.duplicate("a", 81), :passed),
          good
        ] do
      snapshot = Verification.normalize(%{checks: [good, bad]})
      assert snapshot.status == :incomplete
      assert length(snapshot.checks) == 1
    end

    assert Verification.normalize(%{checks: [good], required_ids: ["a", "a"]}).status ==
             :incomplete

    assert Verification.normalize(%{checks: [good], required_ids: ["a", <<255>>]}).status ==
             :incomplete

    assert Verification.normalize(%{checks: Enum.map(1..31, &check("id-#{&1}", :passed))}).status ==
             :incomplete

    assert Verification.normalize(%{checks: nil}).status == :incomplete
    assert Verification.normalize(nil).status == :incomplete
  end

  test "fixtures render variants and escape all caller text" do
    for {variant, label} <- [
          {"default", "Checks passed"},
          {"passed", "Checks passed"},
          {"running", "Checking"},
          {"failed", "Blocked"},
          {"empty", "No check results supplied"}
        ] do
      html =
        render_component(
          &VerificationComponents.verification_checks/1,
          Verification.fixture("verification_checks", variant)
        )

      assert html =~ label
      assert html =~ "do not authorize a release"
    end

    html =
      render_component(&VerificationComponents.verification_checks/1, %{
        id: "checks",
        data: %{
          checks: [
            %{check("a", :passed) | name: "<script>alert(1)</script>"}
            |> Map.put(:details, "<img src=x onerror=alert(1)>")
          ]
        }
      })

    assert html =~ "&lt;script&gt;"
    assert html =~ "&lt;img"
    refute html =~ "<script>"
    refute html =~ "<img"
  end

  test "malformed fields and oversized text are bounded" do
    snapshot =
      Verification.normalize(%{
        checks: [
          %{
            id: "ok",
            required: true,
            status: :nonsense,
            name: String.duplicate("é", 1000),
            details: <<255>>
          }
        ]
      })

    assert snapshot.status == :incomplete
    assert hd(snapshot.checks).status == :unknown
    assert String.length(hd(snapshot.checks).name) == 120
    assert hd(snapshot.checks).details == ""
  end

  test "text over the input byte ceiling falls back before validation" do
    huge = String.duplicate("a", 8_193)
    invalid = String.duplicate("a", 8_192) <> <<255>>

    for value <- [huge, invalid] do
      snapshot =
        Verification.normalize(%{
          checks: [
            %{
              id: "ok",
              required: true,
              status: :passed,
              name: value,
              timing: value,
              details: value
            }
          ]
        })

      assert [%{name: "Check", timing: "", details: ""}] = snapshot.checks
    end

    snapshot =
      Verification.normalize(%{
        checks: [%{id: "ok", required: true, status: :passed, details: <<255>>}]
      })

    assert hd(snapshot.checks).details == ""
  end

  test "accepted check and required IDs do not retain large parent binaries" do
    parent =
      String.duplicate("a", 80) <> String.duplicate("b", 80) <> String.duplicate("x", 1_000_000)

    check_id = binary_part(parent, 0, 80)
    required_id = binary_part(parent, 80, 80)
    assert :binary.referenced_byte_size(check_id) > byte_size(check_id)
    assert :binary.referenced_byte_size(required_id) > byte_size(required_id)

    snapshot =
      Verification.normalize(%{checks: [check(check_id, :passed)], required_ids: [required_id]})

    assert :binary.referenced_byte_size(hd(snapshot.checks).id) == 80
    assert :binary.referenced_byte_size(hd(snapshot.required_ids)) == 80
    assert :binary.referenced_byte_size(hd(snapshot.missing)) == 80
  end
end
