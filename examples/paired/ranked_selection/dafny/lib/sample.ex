defmodule Sample do
  def evaluate(%{"scores" => scores, "threshold" => threshold, "limit" => limit})
      when is_list(scores) and is_integer(threshold) and is_integer(limit) and limit >= 0 do
    if Enum.all?(scores, &is_integer/1) do
      {eligible, ranked, selected} =
        scores
        |> List.to_tuple()
        |> DafnyElixir.M_RankedEligibility.df_Eligible(threshold, 0)
        |> then(fn eligible ->
          {eligible, eligible |> DafnyElixir.M_StableRanking.df_Rank()}
        end)
        |> then(fn {eligible, ranked} ->
          {eligible, ranked, ranked |> DafnyElixir.M_RankedPrefix.df_Take(limit)}
        end)

      %{
        "status" => "ok",
        "eligible" => decode(eligible),
        "ranked" => decode(ranked),
        "selected" => decode(selected)
      }
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp decode(items) do
    items
    |> DafnyElixir.M_RankedReport.df_Encode()
    |> Tuple.to_list()
    |> Enum.map(&Tuple.to_list/1)
  end

  defp invalid, do: %{"status" => "error", "reason" => "invalid_ranked_selection"}
end
