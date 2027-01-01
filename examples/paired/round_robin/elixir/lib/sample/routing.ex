defmodule Sample.Routing do
  def assign(jobs, workers, start) do
    assignments =
      jobs
      |> Enum.with_index()
      |> Enum.map(fn {job, index} -> [job, rem(start + index, workers)] end)

    %{assignments: assignments, workers: workers, start: start}
  end
end
