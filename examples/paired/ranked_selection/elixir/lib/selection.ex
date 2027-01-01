defmodule RankedSelection.Selection do
  @moduledoc "Keeps a bounded prefix of the completed ranking."

  def run(items, limit), do: Enum.take(items, limit)
end
