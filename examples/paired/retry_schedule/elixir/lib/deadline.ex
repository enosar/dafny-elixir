defmodule RetrySchedule.Deadline do
  @moduledoc false

  def schedule(delays, elapsed, deadline) do
    {reversed, _time} =
      Enum.reduce_while(delays, {[], elapsed}, fn delay, {times, time} ->
        next = time + delay

        if time <= deadline and next <= deadline do
          {:cont, {[next | times], next}}
        else
          {:halt, {times, time}}
        end
      end)

    %{delays: delays, scheduled: Enum.reverse(reversed)}
  end
end
