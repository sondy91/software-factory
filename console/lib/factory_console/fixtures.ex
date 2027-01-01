defmodule FactoryConsole.Fixtures do
  @moduledoc "Immutable synthetic snapshots anchored to an explicit reference time."
  alias FactoryConsole.Run

  def snapshots(%DateTime{} = now) do
    [
      run(1, now, :running),
      run(2, now, :blocked,
        problem: "The synthetic prerequisite is missing.",
        remedy: "Review the prerequisite before dispatch."
      ),
      run(3, now, :awaiting_decision),
      run(4, now, :review_ready,
        tests: :passed,
        ci: :passed,
        pr: 42,
        pr_url: "https://example.invalid/pull/42"
      ),
      run(5, now, :failed, tests: :failed),
      run(6, now, :uncertain),
      run(7, DateTime.add(now, -3601), :running),
      run(8, nil, :unavailable)
    ]
  end

  defp run(number, observed_at, stage, fields \\ []) do
    struct!(
      %Run{
        id: "fixture-#{number}",
        issue: "FIXTURE-#{number}",
        attempt: 1,
        observed_at: observed_at,
        stage: stage
      },
      fields
    )
  end
end
