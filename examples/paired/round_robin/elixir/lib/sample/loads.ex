defmodule Sample.Loads do
  def measure(%{assignments: assignments, workers: workers} = route) do
    counts = Enum.frequencies_by(assignments, fn [_job, worker] -> worker end)
    loads = Enum.map(0..(workers - 1), &Map.get(counts, &1, 0))
    Map.put(route, :loads, loads)
  end
end
