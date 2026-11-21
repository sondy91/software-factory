System.put_env("FACTORY_HEX_INTAKE_TEST", "1")
Code.require_file("factory_hex_intake.exs", __DIR__)
ExUnit.start()

defmodule FactoryHexIntakeTest do
  use ExUnit.Case, async: true

  @inner String.duplicate("a", 64)
  @outer String.duplicate("b", 64)
  @lock """
  %{
    "alias_app": {:hex, :example, "1.2.3", "#{@inner}", [:mix], [{:optional_dep, "~> 1.0", [hex: :optional_dep, repo: "hexpm", optional: true]}], "hexpm", "#{@outer}"}
  }
  """
  @now 1_800_000_000

  test "reads public Hex entries as literal data, including aliases and dependency metadata" do
    assert [%{app: :alias_app, package: "example", version: "1.2.3", outer: @outer}] =
             FactoryHexIntake.lock!(@lock)

    assert_raise RuntimeError, fn -> FactoryHexIntake.lock!("System.halt(99)") end
    assert_raise RuntimeError, fn -> FactoryHexIntake.lock!(~s|%{example: File.read!("x")}|) end

    for source <- [
          String.replace(@lock, ~s("hexpm", "#{@outer}"), ~s("other", "#{@outer}")),
          String.replace(@lock, "\"1.2.3\"", "\"../escape\""),
          String.replace(@lock, "[:mix]", "[System.halt(99)]"),
          String.replace(@lock, @outer, "missing")
        ] do
      assert_raise RuntimeError, fn -> FactoryHexIntake.lock!(source) end
    end
  end

  test "uses only the loopback Nexus repository and validates cooldown configuration" do
    target = "http://127.0.0.1:18081/repository/factory-hex"
    assert FactoryHexIntake.mirror!(target) == target
    assert FactoryHexIntake.cooldown!(nil) == 7
    assert FactoryHexIntake.cooldown!("14") == 14
    assert FactoryHexIntake.cooldown_mode!(nil) == :audit
    assert FactoryHexIntake.cooldown_mode!("enforce") == :enforce
    assert_raise RuntimeError, fn -> FactoryHexIntake.cooldown_mode!("off") end

    for url <- [
          "https://repo.hex.pm",
          "http://127.0.0.1:18081/repository/factory-hex?upstream=public",
          "http://127.0.0.1:18081/repository/other",
          "http://127.0.0.1:65536/repository/factory-hex"
        ] do
      assert_raise RuntimeError, fn -> FactoryHexIntake.mirror!(url) end
    end

    for days <- ["0", "91", "14junk"] do
      assert_raise RuntimeError, fn -> FactoryHexIntake.cooldown!(days) end
    end
  end

  test "requires fresh signed metadata, exact checksums, release age, and clear audit evidence" do
    [entry] = FactoryHexIntake.lock!(@lock)
    cooldown = FactoryHexIntake.cooldown!(nil)

    registry = %{
      failed: false,
      published_at: @now - cooldown * 86_400,
      retired: nil,
      advisories: [],
      inner: Base.decode16!(@inner, case: :lower),
      outer: Base.decode16!(@outer, case: :lower)
    }

    assert :ok = FactoryHexIntake.authorize!(entry, registry, @now, cooldown, :enforce)

    fresh = %{registry | published_at: registry.published_at + 1}

    assert %{package: "example", version: "1.2.3", eligible_at: eligible_at} =
             FactoryHexIntake.authorize!(entry, fresh, @now, cooldown, :audit)

    assert eligible_at == @now + 1

    for {change, reason} <- [
          {%{failed: true}, ~r/lookup failed/},
          {%{inner: <<0>>}, ~r/checksums differ/},
          {%{outer: <<0>>}, ~r/checksums differ/},
          {%{published_at: nil}, ~r/publication time unavailable/},
          {%{published_at: registry.published_at + 1}, ~r/cooldown/},
          {%{advisories: ["GHSA-fixture"]}, ~r/advisory/},
          {%{advisories: nil}, ~r/unavailable audit data/},
          {%{retired: :invalid}, ~r/retirement/}
        ] do
      assert_raise RuntimeError, reason, fn ->
        FactoryHexIntake.authorize!(entry, Map.merge(registry, change), @now, cooldown, :enforce)
      end
    end

    for change <- [
          %{failed: true},
          %{outer: <<0>>},
          %{published_at: nil},
          %{advisories: ["GHSA-fixture"]},
          %{retired: :invalid}
        ] do
      assert_raise RuntimeError, fn ->
        FactoryHexIntake.authorize!(entry, Map.merge(fresh, change), @now, cooldown, :audit)
      end
    end
  end
end
