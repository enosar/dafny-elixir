defmodule RetrySchedule.Outcome do
  @moduledoc false

  def attempt(plan, outcomes) do
    {reversed, succeeded} =
      plan.scheduled
      |> Enum.zip(outcomes)
      |> Enum.reduce_while({[], false}, fn
        {time, true}, {times, false} -> {:halt, {[time | times], true}}
        {time, false}, {times, false} -> {:cont, {[time | times], false}}
      end)

    %{
      "status" => "ok",
      "delays" => plan.delays,
      "scheduled" => plan.scheduled,
      "attempted" => Enum.reverse(reversed),
      "succeeded" => succeeded
    }
  end
end
