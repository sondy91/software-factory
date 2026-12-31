Code.require_file("operator_approval.exs", __DIR__)
ExUnit.start()

defmodule OperatorApprovalTest do
  use ExUnit.Case, async: true

  @secret "test-only-operator-secret-32"
  @now 1_800_000_000

  defp attrs(overrides \\ %{}) do
    Map.merge(
      %{
        run_id: "AS-81/run-1",
        action: :publish,
        inputs: %{"base_sha" => "abc123", "head_sha" => "def456", "checks" => ["qa", "ci"]},
        requester: "worker:AS-81/run-1",
        approver: "operator:austin",
        nonce: "nonce-1"
      },
      overrides
    )
  end

  defp context(overrides \\ %{}),
    do: Map.merge(%{run_id: "AS-81/run-1", action: :publish, inputs: attrs().inputs}, overrides)

  defp issue(overrides \\ %{}, ttl \\ 300) do
    OperatorApproval.issue(OperatorApproval.new_store(), @secret, attrs(overrides), @now, ttl)
  end

  test "a distinct operator approval consumes once and completes" do
    assert {:ok, approval, store} = issue()
    assert {:ok, store} = OperatorApproval.begin(store, @secret, approval, context(), @now + 1)

    assert {:error, :already_consumed} =
             OperatorApproval.begin(store, @secret, approval, context(), @now + 1)

    assert {:ok, store} = OperatorApproval.complete(store, approval)
    assert {:error, :not_executing} = OperatorApproval.complete(store, approval)
  end

  test "self-approval is denied at issue even when principals look alike" do
    assert {:error, :self_approval} = issue(%{approver: "worker:AS-81/run-1"})
    assert {:error, :self_approval} = issue(%{requester: "operator:austin"})
  end

  test "same-user bypass is denied: OS user is not a principal and a forged signature fails" do
    assert {:ok, approval, store} = issue()
    forged = %{approval | approver: "operator:other"}
    assert {:error, :changed} = OperatorApproval.begin(store, @secret, forged, context(), @now)

    assert {:error, :bad_signature} =
             OperatorApproval.begin(store, "attacker-secret-32-bytes!", approval, context(), @now)

    assert {:error, :unregistered} =
             OperatorApproval.begin(
               OperatorApproval.new_store(),
               @secret,
               approval,
               context(),
               @now
             )
  end

  test "expiry denies at the deadline and short or long TTLs fail closed" do
    assert {:ok, approval, store} = issue(%{}, 60)

    assert {:error, :expired} =
             OperatorApproval.begin(store, @secret, approval, context(), @now + 60)

    assert {:ok, _store} = OperatorApproval.begin(store, @secret, approval, context(), @now + 59)
    assert {:error, :invalid_ttl} = issue(%{}, 0)
    assert {:error, :invalid_ttl} = issue(%{}, 301)
  end

  test "changing run, action, or inputs after approval invalidates it" do
    assert {:ok, approval, store} = issue()

    assert {:error, :changed_run} =
             OperatorApproval.begin(
               store,
               @secret,
               approval,
               context(%{run_id: "AS-81/run-2"}),
               @now
             )

    assert {:error, :changed_action} =
             OperatorApproval.begin(store, @secret, approval, context(%{action: :retry}), @now)

    changed = %{context() | inputs: %{context().inputs | "head_sha" => "other"}}

    assert {:error, :changed_inputs} =
             OperatorApproval.begin(store, @secret, approval, changed, @now)

    assert {:error, :changed_inputs} =
             OperatorApproval.begin(store, @secret, approval, %{context() | inputs: %{}}, @now)

    assert {:ok, _store} = OperatorApproval.begin(store, @secret, approval, context(), @now)
  end

  test "interruption parks the approval and replay is denied" do
    assert {:ok, approval, store} = issue()
    assert {:ok, store} = OperatorApproval.begin(store, @secret, approval, context(), @now)
    assert {:ok, store} = OperatorApproval.interrupt(store, approval)
    assert {:error, :parked} = OperatorApproval.begin(store, @secret, approval, context(), @now)
    assert {:error, :not_executing} = OperatorApproval.complete(store, approval)
    assert {:error, :not_executing} = OperatorApproval.interrupt(store, approval)
  end

  test "deny by default: unknown actions, duplicate nonces, weak secrets, and malformed inputs" do
    assert {:error, :unknown_action} = issue(%{action: :merge})

    assert {:error, :weak_secret} =
             OperatorApproval.issue(OperatorApproval.new_store(), "short", attrs(), @now)

    assert {:error, :invalid_inputs} = issue(%{inputs: %{"x" => :atom}})
    assert {:error, :invalid_inputs} = issue(%{inputs: "not-a-map"})
    assert {:ok, _approval, store} = issue()
    assert {:error, :duplicate_nonce} = OperatorApproval.issue(store, @secret, attrs(), @now + 1)

    assert {:error, :denied} =
             OperatorApproval.begin(store, @secret, :not_an_approval, context(), @now)
  end

  test "input key order does not change the binding" do
    assert {:ok, approval, store} = issue()
    reordered = %{"checks" => ["qa", "ci"], "head_sha" => "def456", "base_sha" => "abc123"}

    assert {:ok, _store} =
             OperatorApproval.begin(
               store,
               @secret,
               approval,
               %{context() | inputs: reordered},
               @now
             )
  end
end
