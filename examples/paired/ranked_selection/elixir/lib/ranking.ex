defmodule RankedSelection.Ranking do
  @moduledoc "Ranks high scores first, resolving ties by the original position."

  def run(items) do
    Enum.sort_by(items, fn {index, score} -> {-score, index} end)
  end
end
