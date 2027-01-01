defmodule RankedSelection.Eligibility do
  @moduledoc "Tags original positions before applying the inclusive threshold."

  def run(scores, threshold) do
    scores
    |> Enum.with_index()
    |> Enum.filter(fn {score, _index} -> score >= threshold end)
    |> Enum.map(fn {score, index} -> {index, score} end)
  end
end
