defmodule Sample do
  @moduledoc """
  Retry scheduling has an explicit domain of zero through 32 attempts.
  Outcomes have no length bound. All delays and absolute times are exact integers.
  The independent native pipeline preserves observations from all three stages.
  """

  def evaluate(%{
        "base_delay" => base,
        "cap" => cap,
        "max_attempts" => maximum,
        "elapsed" => elapsed,
        "deadline" => deadline,
        "outcomes" => outcomes
      })
      when is_integer(base) and base >= 0 and is_integer(cap) and cap >= 0 and
             is_integer(maximum) and maximum >= 0 and maximum <= 32 and
             is_integer(elapsed) and elapsed >= 0 and
             is_integer(deadline) and deadline >= 0 and is_list(outcomes) do
    if Enum.all?(outcomes, &is_boolean/1) do
      base
      |> RetrySchedule.Backoff.generate(cap, maximum)
      |> RetrySchedule.Deadline.schedule(elapsed, deadline)
      |> RetrySchedule.Outcome.attempt(outcomes)
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp invalid, do: %{"status" => "error", "reason" => "invalid_retry_schedule"}
end
