defmodule Sample.Report do
  def build(%{assignments: assignments, loads: loads, workers: workers, start: start}) do
    next =
      case List.last(assignments) do
        nil -> start
        [_job, worker] -> rem(worker + 1, workers)
      end

    %{"status" => "ok", "assignments" => assignments, "loads" => loads, "next" => next}
  end
end
