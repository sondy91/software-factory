unless Code.ensure_loaded?(FactoryOps), do: Code.require_file("factory_ops.exs", __DIR__)

defmodule FactoryUsage do
  @moduledoc """
  One usage answer for every cloud harness (ADR 0008). A harness supplies a
  reader in usage-read.mjs and reports `usage_limit_exceeded` when a run is cut
  off. The queue and delivery code act only on the answer from `check/3`:
  "available", "limited" (until a reset time), or "unknown".
  """

  # Percent used at which work moves to the local fallback.
  @cutoffs %{"codex" => 90, "grok" => 80}
  @names %{"codex" => "Hosted Codex", "grok" => "Grok"}

  def harnesses, do: Map.keys(@cutoffs)
  def name(harness), do: Map.get(@names, harness, harness)
  def cutoff(harness, cutoffs \\ %{}), do: Map.get(cutoffs || %{}, harness, @cutoffs[harness])

  # --- Deferrals, one per harness ---

  def deferral_path(root, "codex"), do: Path.join(root, "deferral.json")
  def deferral_path(root, harness), do: Path.join(root, "deferral-#{harness}.json")

  def deferral(root, harness, now \\ System.os_time(:second)) do
    case FactoryOps.read(deferral_path(root, harness)) do
      %{"until" => until} = record when is_integer(until) and until > now -> record
      _ -> nil
    end
  end

  def defer!(root, harness, resets_at, reason, now \\ System.os_time(:second), used \\ nil) do
    # Never spin on a stale reset, and recheck at least daily.
    until = resets_at |> max(now + 300) |> min(now + 86_400)

    record = %{
      "until" => until,
      "until_text" => local_time(until),
      "resets_at" => resets_at,
      "reason" => FactoryOps.clean(reason, 300)
    }

    record = if is_number(used), do: Map.put(record, "used", used), else: record
    FactoryOps.write!(deferral_path(root, harness), record)
  end

  def local_time(unix) do
    {{y, mo, d}, {h, mi, _}} = :calendar.system_time_to_local_time(unix, :second)
    :io_lib.format("~4..0B-~2..0B-~2..0B ~2..0B:~2..0B", [y, mo, d, h, mi]) |> to_string()
  end

  # --- Answers ---

  # Options: :cutoffs, :read (harness -> reading), :now, :fresh (ignore stored
  # deferrals and simulation), :simulate.
  def check(root, harness, opts \\ []) do
    now = opts[:now] || System.os_time(:second)
    limit = cutoff(harness, opts[:cutoffs])
    base = %{"harness" => harness, "cutoff" => limit}
    fresh? = opts[:fresh] == true
    stored = unless fresh?, do: deferral(root, harness, now)

    cond do
      not fresh? and simulated?(harness, opts) ->
        Map.merge(base, %{
          "state" => "limited",
          "used" => 100,
          "until" => now + 3600,
          "until_text" => local_time(now + 3600),
          "reason" => "#{name(harness)} usage is exhausted (simulated)."
        })

      stored ->
        # A weekly window resets after the daily recheck. Report the real reset.
        recheck = stored["until"]

        {until, text} =
          case stored["resets_at"] do
            at when is_integer(at) and at > recheck -> {at, local_time(at)}
            _ -> {stored["until"], stored["until_text"]}
          end

        base = if is_number(stored["used"]), do: Map.put(base, "used", stored["used"]), else: base

        Map.merge(base, %{
          "state" => "limited",
          "until" => until,
          "until_text" => text,
          "reason" => "#{name(harness)} is out of usage until #{text}."
        })

      true ->
        answer = Map.merge(base, judge(harness, read(harness, opts), limit, now))

        if answer["state"] == "limited" and opts[:record] != false and File.dir?(root) do
          defer!(root, harness, answer["until"], answer["reason"], now, answer["used"])
        end

        answer
    end
  end

  # The same answer for display, with current percentages even while deferred.
  # `record: false` keeps the reading from starting a deferral.
  def observe(root, harness, opts \\ []) do
    now = opts[:now] || System.os_time(:second)
    reading = if simulated?(harness, opts), do: nil, else: read(harness, opts)
    opts = Keyword.merge(opts, read: fn _ -> reading end, now: now)
    answer = check(root, harness, opts)

    case reading && judge(harness, reading, answer["cutoff"], now) do
      %{"used" => used} ->
        Map.merge(answer, %{"used" => used, "windows" => reading["windows"]})

      _ ->
        answer
    end
  end

  def available?(%{"state" => state}), do: state == "available"
  def limited?(%{"state" => state}), do: state == "limited"

  # The test switch can only take a harness away.
  defp simulated?(harness, opts) do
    value =
      Keyword.get_lazy(opts, :simulate, fn -> System.get_env("FACTORY_SIMULATE_EXHAUSTED") end)

    is_binary(value) and harness in String.split(value, ",", trim: true)
  end

  defp read(harness, opts) do
    (opts[:read] || (&live_read/1)).(harness)
  rescue
    _ -> %{"error" => "the usage check failed"}
  end

  def live_read(harness) do
    home =
      case System.get_env("CODEX_HOME") do
        value when value in [nil, ""] -> Path.join(System.user_home!(), ".software-factory/codex")
        value -> value
      end

    case System.cmd("node", [Path.join(__DIR__, "usage-read.mjs"), harness],
           env: [{"LINEAR_API_KEY", nil}, {"CODEX_HOME", home}],
           stderr_to_stdout: true
         ) do
      {out, 0} -> JSON.decode!(out)
      _ -> %{"error" => "the usage check failed"}
    end
  end

  def judge(harness, reading, limit, now) do
    windows = if is_map(reading), do: reading["windows"]

    cond do
      is_map(reading) and is_binary(reading["error"]) ->
        unknown(harness, reading["error"])

      not (is_list(windows) and windows != [] and Enum.all?(windows, &window?/1)) ->
        unknown(harness, "the reading is incomplete")

      Enum.any?(windows, &(&1["resets_at"] <= now)) ->
        unknown(harness, "the reading is stale")

      true ->
        busiest = Enum.max_by(windows, & &1["used"])
        over = Enum.filter(windows, &(&1["used"] >= limit))
        over = if over == [] and reading["exhausted"] == true, do: [busiest], else: over
        used = busiest["used"]

        if over == [] do
          %{"state" => "available", "used" => used}
        else
          until = over |> Enum.map(& &1["resets_at"]) |> Enum.max()
          why = if is_binary(reading["why"]), do: reading["why"], else: "#{percent(used)} used"

          %{
            "state" => "limited",
            "used" => used,
            "until" => until,
            "until_text" => local_time(until),
            "reason" => "#{name(harness)} is out of usage (#{why}) until #{local_time(until)}."
          }
        end
    end
  end

  defp window?(%{"used" => used, "resets_at" => at}),
    do: is_number(used) and used >= 0 and is_integer(at)

  defp window?(_), do: false

  defp unknown(harness, why),
    do: %{
      "state" => "unknown",
      "until" => nil,
      "until_text" => nil,
      "reason" => "#{name(harness)} usage is unknown: #{FactoryOps.clean(why, 200)}."
    }

  defp percent(used), do: "#{round(used)}%"

  defp left(used), do: "#{percent(max(100 - used, 0))} left"

  # Usage as the share remaining, the way Codex reports it.
  def describe(%{"state" => "available", "used" => used, "cutoff" => cutoff} = answer),
    do: "#{remaining(answer, used)}, switches at #{left(cutoff)}"

  def describe(%{"state" => "limited", "used" => used, "reason" => reason} = answer)
      when is_number(used) do
    why = reason |> bare(answer["harness"]) |> String.replace(~r/ \(\d+% used\)/, "")
    "#{remaining(answer, used)}, #{why}"
  end

  def describe(%{"reason" => reason, "harness" => harness}), do: bare(reason, harness)

  defp bare(reason, harness),
    do:
      String.replace_prefix(reason, name(harness) <> " ", "") |> String.replace_prefix("is ", "")

  defp remaining(%{"windows" => [_, _ | _] = windows}, used) do
    if Enum.all?(windows, &is_integer(&1["minutes"])),
      do: Enum.map_join(windows, ", ", &"#{span(&1["minutes"])} #{left(&1["used"])}"),
      else: left(used)
  end

  defp remaining(_answer, used), do: left(used)

  defp span(10_080), do: "weekly"
  defp span(minutes) when rem(minutes, 1440) == 0, do: "#{div(minutes, 1440)}d"
  defp span(minutes) when rem(minutes, 60) == 0, do: "#{div(minutes, 60)}h"
  defp span(minutes), do: "#{minutes}m"

  def short(harness), do: String.capitalize(harness)
end
