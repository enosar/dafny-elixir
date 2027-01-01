defmodule Sample.Filtering do
  def filter(%{"calibrated" => values} = stages, threshold) do
    Map.put(stages, "kept", Enum.filter(values, fn value -> abs(value) >= threshold end))
  end
end
