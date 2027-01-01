defmodule Sample do
  alias RankedSelection.{Eligibility, Ranking, Selection}

  def evaluate(%{"scores" => scores, "threshold" => threshold, "limit" => limit})
      when is_list(scores) and is_integer(threshold) and is_integer(limit) and limit >= 0 do
    if Enum.all?(scores, &is_integer/1) do
      {eligible, ranked, selected} =
        scores
        |> Eligibility.run(threshold)
        |> then(fn eligible -> {eligible, eligible |> Ranking.run()} end)
        |> then(fn {eligible, ranked} ->
          {eligible, ranked, ranked |> Selection.run(limit)}
        end)

      %{
        "status" => "ok",
        "eligible" => pairs(eligible),
        "ranked" => pairs(ranked),
        "selected" => pairs(selected)
      }
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp pairs(items), do: Enum.map(items, fn {index, score} -> [index, score] end)
  defp invalid, do: %{"status" => "error", "reason" => "invalid_ranked_selection"}
end
