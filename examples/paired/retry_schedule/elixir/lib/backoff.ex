defmodule RetrySchedule.Backoff do
  @moduledoc false

  def generate(base, cap, maximum), do: generate(base, cap, maximum, [])

  defp generate(_base, _cap, 0, delays), do: Enum.reverse(delays)

  defp generate(base, cap, remaining, delays) do
    generate(base * 2, cap, remaining - 1, [min(cap, base) | delays])
  end
end
