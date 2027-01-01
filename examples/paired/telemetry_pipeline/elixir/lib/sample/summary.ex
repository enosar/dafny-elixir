defmodule Sample.Summary do
  def summarize(%{"kept" => values} = stages) do
    summary = %{
      "count" => length(values),
      "sum" => Enum.sum(values),
      "min" => Enum.min(values, fn -> 0 end),
      "max" => Enum.max(values, fn -> 0 end)
    }

    Map.put(stages, "summary", summary)
  end
end
