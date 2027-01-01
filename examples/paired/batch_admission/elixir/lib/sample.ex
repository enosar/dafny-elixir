defmodule Sample do
  @moduledoc false

  def evaluate(%{"budget" => budget, "costs" => costs})
      when is_integer(budget) and budget >= 0 and is_list(costs) do
    if Enum.all?(costs, &(is_integer(&1) and &1 >= 0)) do
      {accepted, remaining} =
        Enum.map_reduce(costs, budget, fn cost, remaining ->
          if cost <= remaining do
            {true, remaining - cost}
          else
            {false, remaining}
          end
        end)

      %{"status" => "ok", "remaining" => remaining, "accepted" => accepted}
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp invalid, do: %{"status" => "error", "reason" => "invalid_batch"}
end
